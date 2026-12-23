import Foundation

/// What can be asked for out loud. The models answer in these words; brain.py tells them what each one means.
public enum Action: String, CaseIterable {
    case open, close, quit, hide, minimize, fullScreen, maximize, leftHalf, rightHalf, newWindow, newTab, closeTab
    case volumeUp, volumeDown, mute, playPause, nextTrack, previousTrack, website, search, reels, larpOn, larpOff, task, unknown
    var takesName: Bool { ![.volumeUp, .volumeDown, .mute, .playPause, .nextTrack, .previousTrack, .reels, .larpOn, .larpOff].contains(self) }
}

public struct Step: Equatable {
    public var action: Action, target: String   // empty: the window in front
    public init(_ action: Action, _ target: String = "") { self.action = action; self.target = target }
}

/// Everything about spoken commands that needs neither the model nor the screen.
public enum Commands {
    static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    private static let pointers: Set<String> = ["this", "it", "that", "the", "a", "my", "current", "window", "app", "program", "tab", "one"]

    /// The model's answer as steps, or nothing at all if any part of it is unclear. `said` is what was really spoken:
    /// small models make names up, so an app is only ever closed if its name was said.
    public static func read(_ answer: String, said: String) -> [Step] {
        let spoken = words(said)
        var out: [Step] = []
        for line in answer.split(whereSeparator: \.isNewline) {
            var parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            // It likes to say "open newTab" and "open website x.com".
            if parts.count > 1, parts[0] == "open", let next = parts[1].split(separator: " ").first, Action(rawValue: String(next)) != nil { parts = parts[1].split(separator: " ", maxSplits: 1).map(String.init) }
            guard let first = parts.first, let action = Action.allCases.first(where: { $0.rawValue.lowercased() == first.lowercased() }), action != .unknown else { return [] }
            var step = Step(action, action.takesName && parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) : "")
            if ![.search, .task].contains(step.action), words(step.target).allSatisfy(pointers.contains) { step.target = "" }
            if [.open, .website, .search, .task].contains(action), step.target.isEmpty { return [] }
            if action == .close || action == .quit {
                if step.target.isEmpty ? !Set(spoken).isDisjoint(with: ["all", "every", "everything"]) : !wasSaid(step.target, spoken) { return [] }
                // "Close Discord" means the app; "close the Discord window" does not.
                if action == .close, !spoken.contains("window") {
                    if !step.target.isEmpty || !Set(spoken).isDisjoint(with: ["app", "program", "application"]) { step.action = .quit }
                    else if spoken.contains("tab") { step.action = .closeTab }
                }
            }
            // Reels opens Instagram itself, and only that.
            if action == .reels, !Set(spoken).isDisjoint(with: ["youtube", "tiktok", "tik", "facebook"]), !spoken.contains("instagram") { return [] }
            if action == .reels, let l = out.last, [.open, .website].contains(l.action), words(l.target).contains("instagram") { out.removeLast() }
            if action == .open, step.target.contains(".") || step.target.lowercased().contains(" dot ") { step.action = .website }
            out.append(step)
        }
        return out.count > 6 ? [] : out
    }
    /// Whole words only, but "WhatsApp" and "whats app" are the same.
    static func wasSaid(_ name: String, _ spoken: [String]) -> Bool {
        // "chrome" is enough for Google Chrome.
        if words(name).contains(where: { $0.count >= 4 && spoken.contains($0) }) { return true }
        let n = words(name).joined()
        return spoken.indices.contains { i in var s = ""; for w in spoken[i...] { s += w; if s == n { return true }; if s.count > n.count { break } }; return false }
    }

    /// Which app is meant: the same name, then whole words of it ("chrome"), then its start, then letters in order ("vs code"). Shorter names win.
    public static func pick(_ name: String, from apps: [[String]]) -> Int? {
        let want = words(name), n = want.joined()
        guard !n.isEmpty else { return nil }
        func rank(_ app: String) -> Int? {
            let w = words(app), a = w.joined()
            if a == n { return 0 }
            if Set(want).isSubset(of: w) { return 1 }
            if n.count >= 3, a.hasPrefix(n) { return 2 }
            guard n.count >= 4, a.first == n.first else { return nil }
            var rest = Substring(n); for c in a where c == rest.first { rest.removeFirst() }
            return rest.isEmpty && want.count > 1 && want.last == w.last ? 3 : nil
        }
        return apps.enumerated().flatMap { i, names in names.compactMap { a in rank(a).map { (i, $0, a.count) } } }.min { ($0.1, $0.2) < ($1.1, $1.2) }?.0
    }

    /// "Engage LARP mode", as Superwhisper may hear it. Nil when anything else is asked, like looking it up.
    public static func larp(_ said: String, on: Bool) -> Bool? {
        let names: Set<String> = ["larp", "larpdive", "larpa", "larper", "larping", "larps", "lark", "larb", "harp"], off: Set<String> = ["off", "disengage", "deactivate", "disable", "stop", "exit", "end", "leave", "kill", "quit", "close"]
        let start: Set<String> = ["engage", "activate", "initiate", "start", "enter", "enable", "open", "turn", "switch", "go", "on", "into", "to", "in", "out", "of", "the", "please", "ok", "okay", "hey", "now", "yo", "can", "could", "you", "let", "lets", "s", "put", "me", "us", "for", "up", "my", "agent", "computer", "mac"]
        var w = words(said)
        if let i = w.firstIndex(where: names.contains), i + 1 < w.count, w[i + 1] == "mode" { w.removeSubrange(i...(i + 1)) } else if let i = w.firstIndex(of: "larpmode") { w.remove(at: i) } else { return nil }
        guard w.allSatisfy({ off.contains($0) || start.contains($0) }) else { return nil }
        return w.contains(where: off.contains) ? false : w.isEmpty ? !on : true
    }

    /// Which of these is a reel's heart, and whether it is on already: it is called Unlike then. It sits above the comment button, unlike the
    /// notifications heart in the side bar, which is also called Like. The smallest one, because the bigger one has the number of likes in it.
    public static func heart(_ items: [Item]) -> (at: Int, liked: Bool)? {
        func called(_ x: Item, _ names: Set<String>) -> Bool { x.kind == "button" && words(x.label).count <= 3 && words(x.label).first.map(names.contains) == true }
        guard let c = items.first(where: { called($0, ["comment"]) }) else { return nil }
        return items.indices.filter { called(items[$0], ["like", "unlike"]) && abs(items[$0].rect.midX - c.rect.midX) < 20 && abs(items[$0].rect.midY - c.rect.midY) < 150 }
            .min { items[$0].rect.height < items[$1].rect.height }.map { ($0, words(items[$0].label)[0] == "unlike") }
    }

    /// The speaker button of the reel on show, and whether its sound is on. The whole video goes by the same name, and so does the end of the reel before, higher up.
    public static func speaker(_ items: [Item]) -> (at: Int, on: Bool)? {
        items.indices.filter { ["Audio is muted", "Audio is playing"].contains(items[$0].label) && items[$0].rect.height < 60 }
            .max { items[$0].rect.midY < items[$1].rect.midY }.map { ($0, items[$0].label == "Audio is playing") }
    }

    /// One step that closes nothing: it goes ahead by itself unless it is stopped.
    public static func simple(_ steps: [Step]) -> Bool { steps.count == 1 && ![.close, .quit, .closeTab, .task].contains(steps[0].action) }

    /// The steps in plain words, to be checked before they are done. `front` is the app in front now, which is what "this" means.
    public static func describe(_ steps: [Step], front: String) -> [String] {
        var now = front
        return steps.map { s in
            let app = s.target.isEmpty ? now : s.target
            switch s.action {
            case .open: now = app; return "Open \(app)"
            case .close: return "Close the \(app) window"
            case .quit: return "Quit \(app)"
            case .hide: return "Hide \(app)"
            case .minimize: return "Minimize \(app)"
            case .fullScreen: now = app; return "Turn full screen on or off for \(app)"
            case .maximize: now = app; return "Make \(app) fill the screen"
            case .leftHalf: now = app; return "Put \(app) on the left"
            case .rightHalf: now = app; return "Put \(app) on the right"
            case .newWindow: now = app; return "Open a new \(app) window"
            case .newTab: now = app; return "Open a new tab in \(app)"
            case .closeTab: return "Close the tab in \(app)"
            case .volumeUp: return "Turn the volume up"
            case .volumeDown: return "Turn the volume down"
            case .mute: return "Mute or unmute"
            case .playPause: return "Play or pause"
            case .nextTrack: return "Next track"
            case .previousTrack: return "Previous track"
            case .website: return "Go to \(page(s)?.host ?? s.target)"
            case .search: return "Search the web for “\(s.target)”"
            case .reels: return "Scroll Instagram Reels"
            case .larpOn: return "Engage LARP mode"
            case .larpOff: return "Turn LARP mode off"
            case .task: return s.target.prefix(1).uppercased() + s.target.dropFirst()
            case .unknown: return "Nothing"
            }
        }
    }

    /// Asked for like apps, but usually websites. An installed app with the name goes first.
    public static let sites: Set<String> = ["youtube", "gmail", "twitter", "instagram", "facebook", "reddit", "netflix", "github", "linkedin", "tiktok", "amazon", "google", "twitch", "soundcloud"]

    /// Only ever a plain https page.
    public static func page(_ step: Step) -> URL? {
        var c = URLComponents(); c.scheme = "https"
        if step.action == .search { c.host = "www.google.com"; c.path = "/search"; c.queryItems = [URLQueryItem(name: "q", value: step.target)]; return c.url }
        var host = step.target.lowercased().replacingOccurrences(of: " dot ", with: ".").replacingOccurrences(of: " ", with: "")
        if let r = host.range(of: "://") { host = String(host[r.upperBound...]) }
        host = String(host.prefix { $0 != "/" })
        guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }), host.contains(where: \.isLetter) else { return nil }
        c.host = host.contains(".") ? host : host + ".com"
        return c.url
    }
}
