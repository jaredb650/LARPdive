import CoreGraphics
import Foundation

/// Something on screen that can be clicked, typed into or read.
public struct Item: Equatable {
    public var kind: String, label: String, rect: CGRect, isText: Bool
    public init(_ kind: String, _ label: String, _ rect: CGRect = .zero, isText: Bool = false) { self.kind = kind; self.label = label; self.rect = rect; self.isText = isText }
}

/// Getting something done inside an app, one move at a time. The model picks the moves; what it may do is decided here.
public enum Agent {
    public enum Move: Equatable { case click(Int), type(Int, String), enter, scroll(down: Bool, Int?), back, wait, done, stuck(String) }

    public static func prompt(goal: String, place: String, past: [String], items: [Item]) -> String {
        "Goal: \(goal)\nPlace: \(place)\nDone so far: \(past.isEmpty ? "nothing" : past.suffix(8).joined(separator: "; "))\nOn screen:\n"
            + items.enumerated().map { "\($0 + 1) \($1.kind) \($1.label)" }.joined(separator: "\n")
    }
    /// The move on the last line, or nil if it is none. It only ever types words that were in the goal, so a page cannot dictate them.
    public static func read(_ answer: String, items: [Item], goal: String) -> Move? {
        guard let line = answer.split(whereSeparator: \.isNewline).last else { return nil }
        let parts = line.split(separator: " ", maxSplits: 2).map(String.init), rest = parts.dropFirst().joined(separator: " ")
        func item(_ s: String?) -> Int? { s.flatMap { Int($0) }.flatMap { items.indices.contains($0 - 1) ? $0 - 1 : nil } }
        switch parts.first?.lowercased() {
        case "click": return item(parts.dropFirst().first).map { .click($0) }
        case "type":
            guard parts.count == 3, let i = item(parts[1]), items[i].isText else { return nil }
            let words = Commands.words(parts[2]), said = Set(Commands.words(goal))
            return !words.isEmpty && said.isSuperset(of: words) ? .type(i, parts[2].trimmingCharacters(in: CharacterSet(charactersIn: "\"“” "))) : nil
        case "enter": return .enter
        case "scroll": return parts.count > 1 && ["up", "down"].contains(parts[1]) ? .scroll(down: parts[1] == "down", item(parts.count > 2 ? parts[2] : nil)) : nil
        case "back": return .back
        case "wait": return .wait
        case "done": return .done
        case "stuck": return .stuck(rest)
        default: return nil
        }
    }
    private static let lasting: Set<String> = ["send", "post", "publish", "share", "submit", "confirm", "accept", "agree", "allow", "call", "reply", "follow", "unfollow", "block", "report", "subscribe", "unsubscribe",
                                               "join", "leave", "archive", "clear", "reset", "install", "transfer", "donate", "book", "reserve", "logout", "signout", "deactivate", "unsend", "format", "move"]
    /// Whether a person has to say yes first: buttons that send, spend or change something for good. A long label is a message or an article, not a button.
    public static func asks(_ label: String) -> Bool {
        let w = Commands.words(label)
        return isRisky(label) || w.count <= 4 && !Set(w).isDisjoint(with: lasting) || ["log out", "sign out"].contains(w.prefix(2).joined(separator: " "))
    }
    /// Return searches in a search box; anywhere else it may send.
    public static func searches(_ box: Item?) -> Bool { box.map { !Set(Commands.words($0.kind + " " + $0.label)).isDisjoint(with: ["search", "find", "address", "filter"]) } ?? false }
}
