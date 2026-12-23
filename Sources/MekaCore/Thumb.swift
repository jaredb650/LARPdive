/// A thumb up or down that is held for a moment.
public struct Thumb {
    /// Seconds it has to be held, so a hand on its way to something else does not answer.
    public static let needed = 0.5
    /// The answer being held, and how far along it is, 0...1.
    public private(set) var up: Bool?, hold = 0.0
    private var since = 0.0, last = -1e9, far: Double
    /// `far` is how much a thumb down has to stick out, in hand widths.
    public init(far: Double = 0.2) { self.far = far }

    /// True for up, false for down. The other fingers are folded, and the tip of the thumb is clearly the highest or lowest point of the hand.
    public static func read(_ h: Hand, far: Double = 0.2) -> Bool? {
        guard let f = Features(h), (0...3).allSatisfy(f.folded), h.conf[4] > 0.3 else { return nil }
        let tip = h.pts[4], way = tip - h.pts[2], rest = (h.pts.indices.filter { !(1...4).contains($0) && h.conf[$0] > 0.2 }).map { h.pts[$0].y }
        guard let top = rest.min(), let bottom = rest.max() else { return nil }
        // Measured on photos: real thumbs up stand out by 0.64 or more. Thumbs down are often slanted, and a wrong "no" does no harm.
        if tip.y < top - 0.5 * f.scale, -way.y > abs(way.x) { return true }
        if tip.y > bottom + far * f.scale, way.y > 0.25 * abs(way.x) { return false }
        return nil
    }
    /// The answer, once it has been held long enough. Two hands that disagree are no answer.
    public mutating func feed(_ hands: [Hand], _ t: Double) -> Bool? {
        let seen = Set(hands.compactMap { Self.read($0, far: far) })
        if seen.count == 1 {
            if seen.first != up || t - last > 0.2 { up = seen.first; since = t }
            last = t
        } else if !seen.isEmpty || t - last > 0.2 { up = nil }   // a dropped picture or two is fine
        hold = up == nil ? 0 : min(1, (last - since) / Self.needed)
        return hold >= 1 ? up : nil
    }
}

/// A thumb down at any other time: once is Escape, twice in a row empties the text box.
public struct Nope {
    public enum Sign { case once, twice }
    /// How soon after one thumb down has gone the next has to begin.
    public static let between = 1.2
    // A thumb that is already down at the start answered a question, so it has to go away first.
    private enum Stage { case waiting, ready, holding, done }
    // Measured on 185 minutes of recordings: hands that meant it stick out by 0.35 or more, most fists that look like it by less.
    private var thumb = Thumb(far: 0.35), stage = Stage.waiting, again = false, seen = -1e9
    public init() {}

    public mutating func feed(_ hands: [Hand], _ t: Double) -> Sign? {
        let answer = thumb.feed(hands, t)
        guard thumb.up == false else { stage = .ready; return nil }
        if stage == .ready { stage = .holding; again = t - seen < Self.between }
        if stage == .done, !again { seen = t }
        guard stage == .holding, answer == false else { return nil }
        stage = .done; seen = again ? -1e9 : t
        return again ? .twice : .once
    }
}

/// What a hand says while Reels scrolls: thumb up likes it, thumb down skips it, and an open palm closing into a fist stops.
public struct ReelSigns {
    public enum Sign { case like, skip, stop }
    /// A sign has begun but not been held long enough yet. The reel it is meant for has to stay.
    public private(set) var pending = false
    // Nothing counts until the hand that gave the command has let go, and each sign counts once however long it is held.
    private var thumb = Thumb(), ready = false, last: Sign?
    /// The open palm, and since when it has been a fist. A fist by itself means nothing: a thumb on its way up or down looks like one.
    private var palm: (from: Double, last: Double, at: P, size: Double)?, shut: Double?
    /// Measured on 146 minutes of recordings: with 0.6 none of 43 real thumbs came out as a stop, with 0.4 three did.
    static let palmHold = 0.15, fistHold = 0.6
    public init() {}

    private mutating func closed(_ hands: [Hand], _ t: Double) -> Bool {
        let tune = Tuning()
        var fist = false, read = false
        for h in hands {
            guard let f = Features(h) else { continue }
            read = true
            let near = palm.map { (f.center - $0.at).len < 1.5 * $0.size } ?? false
            if f.openness > tune.palmAbove, !f.pointing {
                if near, t - palm!.last < 0.3 { palm = (palm!.from, t, f.center, f.scale) } else if palm.map({ t - $0.last > 0.3 }) ?? true { palm = (t, t, f.center, f.scale) }
            } else if near, f.openness < tune.fistBelow, Thumb.read(h) == nil { fist = true }
        }
        guard let p = palm, p.last - p.from >= Self.palmHold, fist, shut != nil || t - p.last < 0.5 else { if read { shut = nil }; return false }
        shut = shut ?? t
        guard t - shut! >= Self.fistHold else { return false }
        palm = nil; shut = nil; return true
    }

    public mutating func feed(_ hands: [Hand], _ t: Double) -> Sign? {
        if closed(hands, t) { return .stop }
        let answer = thumb.feed(hands, t)
        let now: Sign? = thumb.up.map { $0 ? .like : .skip }
        if now == nil { ready = true; last = nil }
        pending = shut != nil
        guard ready, let now, now != last else { return nil }
        guard answer != nil else { pending = true; return nil }
        last = now; return now
    }
}
