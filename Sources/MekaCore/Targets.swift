import CoreGraphics

public struct Target: Equatable {
    public var rect: CGRect, isText: Bool, risky: Bool
    public init(rect: CGRect, isText: Bool = false, risky: Bool = false) { self.rect = rect; self.isText = isText; self.risky = risky }
}

/// The thing under the small reticle, if there is one close by.
public struct Picker {
    public static let reach = 45.0
    public private(set) var pick: Target?
    public init() {}
    public mutating func clear() { pick = nil }

    /// For a pointing finger: it clicks its very spot, so only something that needs a second yes is worth lighting up.
    public mutating func exact(_ targets: [Target], at p: CGPoint) { pick = targets.first { $0.risky && $0.rect.contains(p) } }

    static func score(_ r: CGRect, _ p: CGPoint) -> Double {
        let gap = hypot(max(0, abs(r.midX - p.x) - r.width / 2), max(0, abs(r.midY - p.y) - r.height / 2))
        return gap > reach ? .infinity : gap * 1.5 + 0.2 * min(60, hypot(r.midX - p.x, r.midY - p.y))
    }
    public mutating func update(_ targets: [Target], at p: CGPoint) {
        guard let best = targets.min(by: { Self.score($0.rect, p) < Self.score($1.rect, p) }), Self.score(best.rect, p) < .infinity else { pick = nil; return }
        // Sitting between two things must not flicker.
        if let old = pick, targets.contains(old), Self.score(old.rect, p) < Self.score(best.rect, p) + 5 { return }
        pick = best
    }

    /// Middle of small things; for big ones, the spot being pointed at, kept inside the edges.
    public static func clickPoint(_ r: CGRect, _ aim: CGPoint) -> CGPoint {
        func along(_ lo: Double, _ size: Double, _ a: Double) -> Double {
            size < 160 ? lo + size / 2 : min(lo + size - 20, max(lo + 20, a))
        }
        return CGPoint(x: along(r.minX, r.width, aim.x), y: along(r.minY, r.height, aim.y))
    }
}

private let riskWords: Set<String> = ["delete", "remove", "erase", "trash", "buy", "pay", "purchase", "order", "quit", "discard", "uninstall", "checkout"]
public func isRisky(_ label: String) -> Bool {
    label.count < 60 && label.lowercased().split(whereSeparator: { !$0.isLetter }).contains { riskWords.contains(String($0)) }
}
