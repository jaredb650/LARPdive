import Foundation

/// What one hand is doing on its own, judged over the last few pictures so a single misread one does not matter.
struct Track {
    enum Kind { case point, open, closed, half }
    let id: Int
    var t: Double, center: P, scale: Double, hand: Hand, features: Features
    private(set) var votes: [(t: Double, kind: Kind)] = []

    static func kind(_ f: Features) -> Kind {
        if f.pointing { return .point }
        if f.openness < 0.5 || (0...3).filter({ f.folded($0) }).count >= 3 { return .closed }
        return f.openness > 0.65 ? .open : .half
    }
    init(id: Int, _ h: Hand, _ f: Features, _ t: Double) { self.id = id; self.t = t; center = f.center; scale = f.scale; hand = h; features = f; vote() }
    mutating func see(_ h: Hand, _ f: Features, _ t: Double) { self.t = t; center = f.center; scale = f.scale; hand = h; features = f; vote() }
    private mutating func vote() { votes.append((t, Self.kind(features))); votes.removeAll { $0.t < t - 0.3 } }
    func mostly(_ k: Kind) -> Bool { votes.count >= 3 && Double(votes.filter { $0.kind == k }.count) >= 0.5 * Double(votes.count) }
    /// How far a hand seen now is from being this one; nil if it cannot be.
    func gap(_ f: Features, _ now: Double) -> Double? { let d = (f.center - center).len; return d > scale * (0.9 + (now - t) * 6) ? nil : d }
}

/// Strokes the finger can make. Down starts a spoken command, the others type something.
public enum Swipe: String { case left, right, up, down }

/// Gesture mode: one hand points, the other is held open. Nothing counts until the open hand closes; it is the record button.
/// While it is a fist the finger draws, and when it opens again the line is read. So the finger can go back and start over freely.
/// A pinch of that hand instead clicks where the finger points. A pinch of the pointing hand takes hold of the whole screen.
public struct Stylus {
    public enum Result: Equatable { 
        case swipe(Swipe), unclear, click(P)
        case drag(Double), drop(Double)   // in screens since the pinch, right is positive; then screens per second on letting go
    }
    public private(set) var active = false, recording = false
    /// The fingertip in the camera picture.
    public private(set) var tip = P(0, 0)
    /// How long both must be held before it starts, how long the fist must last to be one, how long a hand may go unseen.
    public static let hold = 0.15, fist = 0.1, lost = 0.5
    /// A fist has to last this long to draw. In recordings, hands on their way to something else closed for under 0.25 s, right after a click
    /// most of all, and had the thumb far from the finger; real drawings had them close together.
    public static let drawFist = 0.2, afterClick = 0.7, fistPinch = 0.7
    /// A line has to be this many hand widths long, and may stray this share of its length.
    public static let length = 0.8, stray = 0.35

    private var tracks: [Track] = [], next = 0, finger = -1, other = -1, since: Double?, seen = -1e9
    private var steady = Steady(), trail: [(t: Double, p: P)] = [], fingerAt = 0.0, clickedAt = -1e9
    private var openSince: Double?, closedSince: Double?, closedAt = 0.0, from = 0.0, ready = false
    private var touch: (t: Double, tip: P, done: Bool)?
    private var grip: (since: Double, last: Double, held: Bool, path: [(t: Double, x: Double)])?, gripSteady = Steady()
    /// Hand travel that drags the screen all the way over, in picture heights.
    public static let travel = 0.3
    public var dragging: Bool { grip?.held ?? false }
    public var busy: Bool { recording || dragging }
    /// Reserve both hands while recognizing the entry pose, including transitions into a desktop drag.
    public var usingHands: Bool { active || since != nil }
    public init() {}

    /// Reports a line on the frame the fist opens. `hold` can be made longer while asleep.
    public mutating func feed(_ hands: [Hand], _ t: Double, hold: Double = Stylus.hold) -> Result? {
        follow(hands, t)
        guard active else {
            let here = tracks.filter { t - $0.t < 0.15 }
            if let p = here.first(where: { $0.mostly(.point) }), let o = here.first(where: { $0.id != p.id && $0.mostly(.open) }), (p.center - o.center).len > 1.2 * max(p.scale, o.scale) {   // not one hand seen twice
                if since == nil { since = t }
                seen = t
                if t - since! >= hold {
                    active = true; finger = p.id; other = o.id; fingerAt = t; since = nil
                    steady = Steady(); trail = []; closedSince = nil; openSince = nil; touch = nil; grip = nil; ready = true; recording = false
                    move(p.hand, t)
                }
            } else if t - seen > 0.2 { since = nil }
            return nil
        }
        // A hand that jumped too far to be recognised comes back as a new one: give it its old job.
        func missing(_ id: Int) -> Bool { tracks.first { $0.id == id }?.t != t }
        if missing(finger), let n = tracks.first(where: { $0.id != other && $0.t == t && $0.mostly(.point) }) { finger = n.id }
        if missing(other), let n = tracks.first(where: { $0.id != finger && $0.t == t && $0.mostly(.open) }) { other = n.id }
        if !recording, touch == nil, let r = pull(t) { return r.out }
        if let f = tracks.first(where: { $0.id == finger }), f.t == t, !f.features.folded(0), !f.features.flat, f.hand.conf[8] > 0.2 { fingerAt = t; move(f.hand, t) }
        guard t - fingerAt < Self.lost, let o = tracks.first(where: { $0.id == other }) else { active = false; recording = false; return nil }
        guard o.t == t else { return nil }
        if ready, !recording, (1...3).filter({ o.features.folded($0) }).count <= 1, pinching(o.features, already: touch != nil) {
            // The finger may twitch along with the other hand: click where it was when the touch began.
            if touch == nil { touch = (t, tip, false) }
            closedSince = nil
            guard let c = touch, !c.done, t - c.t >= Tuning().pinchHold else { return nil }
            touch!.done = true; clickedAt = t
            return .click(c.tip)
        }
        touch = nil
        switch Track.kind(o.features) {
        case .open:
            if openSince == nil { openSince = t }
            guard t - openSince! >= Self.fist else { return nil }   // one misread picture does not end the line
            closedSince = nil; ready = true
            if recording { recording = false; return read(tracks.first { $0.id == finger }?.scale ?? o.scale) }
        case .closed, .point:   // a closing hand can look like one finger; this one is not the pointing hand
            openSince = nil; closedAt = t
            if closedSince == nil {
                guard t - clickedAt > Self.afterClick, o.features.pinch < Self.fistPinch else { return nil }
                closedSince = t
            }
            if ready, t - closedSince! >= Self.drawFist { ready = false; recording = true; from = closedSince! }
        case .half: break
        }
        return nil
    }

    /// Thumb and finger touch, with the finger reaching out. In a fist they can touch too, but then it is folded away.
    private func pinching(_ f: Features, already: Bool) -> Bool { f.pinch < (already ? Tuning().pinchOff : Tuning().pinchOn) && f.reach[0] > 0.4 }

    private struct Held { var out: Result? }
    /// The pointing hand's pinch, from the first touch to a moment after the last. Nil when there is none and the finger is free.
    private mutating func pull(_ t: Double) -> Held? {
        let f = tracks.first { $0.id == finger }, seen = f?.t == t
        if seen, let f, pinching(f.features, already: grip != nil), grip != nil || tracks.first(where: { $0.id == other })?.mostly(.open) == true {
            if grip == nil { grip = (t, t, false, []); gripSteady = Steady() }
            let x = gripSteady.next(f.center, t).x
            fingerAt = t; grip!.last = t; closedSince = nil
            guard t - grip!.since >= Tuning().pinchHold else { return Held(out: nil) }
            grip!.held = true; grip!.path.append((t, x))
            return Held(out: .drag((x - grip!.path[0].x) / Self.travel))
        }
        guard let g = grip else { return nil }
        // One misread picture, or a hand out of sight for a moment, does not let go.
        if tracks.contains(where: { $0.id == other }), t - g.last < (seen ? Tuning().pinchHold : Self.lost) { return Held(out: nil) }
        grip = nil; trail = []
        guard g.held else { return nil }
        // Speed from before the fingers began to part.
        let p = g.path.filter { $0.t > g.last - 0.2 && $0.t <= g.last - 0.03 }
        guard seen, let a = p.first, let b = p.last, b.t - a.t > 0.04 else { return Held(out: .drop(0)) }
        return Held(out: .drop((b.x - a.x) / (b.t - a.t) / Self.travel))
    }

    /// What the finger has drawn since the fist closed, without the part where it is already opening.
    public var line: [P] { trail.filter { $0.t >= from && $0.t <= closedAt }.map(\.p) }

    /// Nil when the finger hardly moved: then nothing was meant.
    private func read(_ hand: Double) -> Result? {
        let l = line
        guard let a = l.first, let b = l.last, l.contains(where: { ($0 - a).len >= 0.4 * hand }) else { return nil }
        guard (b - a).len >= Self.length * hand else { return .unclear }
        let d = b - a, n = d.len
        for p in l {
            let q = p - a
            guard abs(q.x * d.y - q.y * d.x) / n <= Self.stray * n, (-0.25...1.25).contains((q.x * d.x + q.y * d.y) / (n * n)) else { return .unclear }
        }
        if abs(d.y) < 0.6 * abs(d.x) { return .swipe(d.x < 0 ? .left : .right) }
        if abs(d.x) < 0.6 * abs(d.y) { return .swipe(d.y < 0 ? .up : .down) }
        return .unclear
    }

    /// Each hand keeps its identity: closest pairs first, and whatever is left over is a new hand.
    private mutating func follow(_ hands: [Hand], _ t: Double) {
        tracks.removeAll { t - $0.t > Self.lost }
        var left = hands.compactMap { h in Features(h).map { (h, $0) } }, free = Set(tracks.indices)
        while let best = free.flatMap({ i in left.indices.compactMap { j in tracks[i].gap(left[j].1, t).map { (i, j, $0) } } }).min(by: { $0.2 < $1.2 }) {
            tracks[best.0].see(left[best.1].0, left[best.1].1, t); free.remove(best.0); left.remove(at: best.1)
        }
        for (h, f) in left { tracks.append(Track(id: next, h, f, t)); next += 1 }
    }
    private mutating func move(_ h: Hand, _ t: Double) {
        let now = steady.next(h.pts[8], t); tip = steady.ahead; trail.append((t, now)); trail.removeAll { $0.t < (recording ? max(from, t - 10) : t - 0.8) }
    }
}

extension Features {
    /// How this hand is being read right now, for the camera panel.
    public var sign: String { switch Track.kind(self) { case .point: "☝️"; case .open: "✋"; case .closed: "✊"; case .half: "…" } }
}
