import Foundation

public struct P: Equatable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public static func + (a: P, b: P) -> P { P(a.x + b.x, a.y + b.y) }
    public static func - (a: P, b: P) -> P { P(a.x - b.x, a.y - b.y) }
    public static func * (a: P, k: Double) -> P { P(a.x * k, a.y * k) }
    public var len: Double { (x * x + y * y).squareRoot() }
}

/// 21 joints: wrist, then thumb, index, middle, ring, little, each from knuckle to tip.
/// Mirrored so right is the user's right; y points down; both axes in units of picture height.
public struct Hand {
    public var t: Double, pts: [P], conf: [Double]
    public init(t: Double, pts: [P], conf: [Double]) { self.t = t; self.pts = pts; self.conf = conf }
}

/// Measured against the size of the hand, so distance to the camera does not matter.
public struct Features {
    public var scale: Double, center: P
    public var reach: [Double], straight: [Double]   // index, middle, ring, little
    /// 0 is a tight fist, 1 a flat open hand.
    public var openness: Double
    public var pinch: Double, thumbOut: Double
    /// Folded fingers seen from the palm side are long and straight in the picture, but run back towards the wrist.
    private var back = [false, false, false, false]
    /// How well each finger runs along with the index finger: 1 the same way, -1 opposite.
    private var along: [Double] = []

    public init?(_ h: Hand) {
        guard h.pts.count == 21, h.conf.count == 21 else { return nil }
        let p = h.pts, knuckles = [5, 9, 13, 17]
        guard knuckles.allSatisfy({ h.conf[$0] > 0.25 }) else { return nil }
        let palm = h.conf[0] > 0.3 ? (p[0] - p[9]).len * 0.85 : 0
        scale = max((p[5] - p[17]).len, palm)
        guard scale > 0.09 else { return nil }   // smaller than this is a ghost, not a hand at a desk
        center = knuckles.reduce(P(0, 0)) { $0 + p[$1] } * 0.25
        reach = []; straight = []
        for k in knuckles {
            let d = (p[k + 3] - p[k]).len
            let path = (p[k + 1] - p[k]).len + (p[k + 2] - p[k + 1]).len + (p[k + 3] - p[k + 2]).len
            reach.append(d / scale)
            straight.append(path > 0 ? d / path : 0)
        }
        let up = center - p[0], ways = knuckles.map { p[$0 + 3] - p[$0] }
        func cos(_ a: P, _ b: P) -> Double { let l = a.len * b.len; return l > 0 ? (a.x * b.x + a.y * b.y) / l : 1 }
        if h.conf[0] > 0.3, up.len > 0.45 * scale { back = ways.map { cos($0, up) < -0.35 } }
        along = ways.map { cos($0, ways[0]) }
        openness = 0
        for i in 0..<4 where !back[i] { openness += min(1, reach[i] / (i == 3 ? 0.75 : 1), straight[i]) / 4 }
        pinch = min(h.conf[4], h.conf[8]) > 0.3 ? (p[4] - p[8]).len / scale : 9
        thumbOut = h.conf[4] > 0.3 ? (p[4] - p[5]).len / scale : 0
    }
    /// The index finger is out and the others are not, whichever way it points. They may be loosely curled as long as it
    /// clearly stands out. Aimed at the camera it looks short, and then the others must be plainly folded.
    public var pointing: Bool {
        guard straight[0] > 0.85, reach[0] > 0.35, !back[0] else { return false }
        if (1...3).allSatisfy({ folded($0) || along[$0] < 0.3 }) { return true }
        return reach[0] > 0.6 && (1...3).allSatisfy { folded($0) || along[$0] < 0.3 || reach[$0] * ($0 == 3 ? 1.25 : 1) < reach[0] * 0.72 }
    }
    /// Every finger plainly out, side by side.
    public var flat: Bool { !pointing && (0...3).allSatisfy { !folded($0) && straight[$0] > 0.85 && reach[$0] > ($0 == 3 ? 0.45 : 0.6) && along[$0] > 0.5 } }
    /// The looser test for a finger that was already up.
    public var points: Bool { !folded(0) && folded(1) && folded(2) && folded(3) }
    public func folded(_ i: Int) -> Bool { back[i] || reach[i] < 0.5 || straight[i] < 0.75 }
}

/// Follows one hand when two are in view, so the circle never jumps from one to the other.
public struct HandChooser {
    private var last: (t: Double, center: P, scale: Double)?, needsPalm = false
    public init() {}
    /// Forget this hand and wait for an open one, left or right.
    public mutating func release() { last = nil; needsPalm = true }
    public mutating func choose(_ hands: [Hand]) -> Hand? {
        let seen = hands.compactMap { h in Features(h).map { (h, $0) } }.filter { !needsPalm || $0.1.openness > 0.8 }
        guard let t = seen.first?.0.t else { return nil }
        var pick: (Hand, Features)?
        if let l = last, t - l.t < 0.4 {
            pick = seen.min { ($0.1.center - l.center).len < ($1.1.center - l.center).len }
            if let p = pick, (p.1.center - l.center).len > l.scale * (0.9 + (t - l.t) * 6) { return nil }   // that is the other hand
        } else { pick = seen.min { $0.1.center.y < $1.1.center.y } }                                          // the raised one
        needsPalm = false
        if let p = pick { last = (t, p.1.center, p.1.scale) }
        return pick?.0
    }
}

/// Spread two open palms to show all windows. Bring them side by side to return.
public struct BothHands {
    private struct Pair {
        let t: Double, left: P, right: P, width: Double
        var gap: Double { (right - left).len / width }

        init?(_ hands: [Hand], _ t: Double, closing: Bool) {
            func palm(_ f: Features) -> Bool {
                // Fingers can look bent as the palms turn toward each other.
                if closing { return !f.pointing && f.openness > 0.72 && f.pinch > Tuning().pinchOn }
                return f.flat && f.pinch > Tuning().pinchOff
            }
            guard hands.count == 2, let a = Features(hands[0]), let b = Features(hands[1]),
                  palm(a), palm(b) else { return nil }
            self.t = t
            (left, right) = a.center.x < b.center.x ? (a.center, b.center) : (b.center, a.center)
            width = (a.scale + b.scale) / 2
            guard right.x - left.x >= 0.85 * width else { return nil } // one palm seen twice
        }

        /// Catch the inward stroke before the camera merges both palms into one.
        func converged(from start: Pair, via previous: Pair) -> Bool {
            let unit = max(width, start.width)
            let l = left - start.left, r = start.right - right
            return gap <= 3.15 && t - start.t >= 0.08
                && min(l.x, r.x) >= 0.5 * unit && l.x + r.x >= 1.5 * unit
                && l.x > abs(l.y) && r.x > abs(r.y)
                && previous.left.x - start.left.x > 0.25 * unit
                && start.right.x - previous.right.x > 0.25 * unit
        }

        func spread(from start: Pair) -> Bool {
            let l = start.left - left, r = right - start.right, unit = max(width, start.width)
            return t - start.t >= 0.08 && l.x > abs(l.y) && r.x > abs(r.y)
                && min(l.x, r.x) >= 0.45 * unit && l.x + r.x >= 1.3 * unit
        }
    }

    private var trail: [Pair] = [], closeSince: Double?, wasSpreading = false
    private var inOverview = false, fired = false, settleUntil = -Double.infinity
    public var ready: Bool { !fired && trail.count >= 3 }
    public init() {}

    public mutating func feed(_ hands: [Hand], _ t: Double, overview: Bool = false,
                              enabled: Bool = true, awake: Bool = true) -> Bool {
        // Ignore the hands separating again on release. Start the next spread with fresh samples.
        guard t >= settleUntil else { return false }
        let gap = t - (trail.last?.t ?? t)
        if !enabled || overview != inOverview || gap > (overview ? 0.125 : 0.1) {
            self = BothHands()
            inOverview = overview
        }
        guard enabled else { return false }
        guard let pair = Pair(hands, t, closing: overview) else {
            // At contact Vision sometimes merges the hands or misreads a thumb for a frame.
            // Keep only the approach history, never count an invalid frame toward a hold.
            if overview { closeSince = nil }
            else if hands.count >= 2 { self = BothHands() }
            wasSpreading = false
            return false
        }
        if fired { trail = [pair]; return false }
        trail.removeAll { t - $0.t > 0.65 }
        trail.append(pair)
        // Keep the start of a spread during wake-up, without acting before the palm wakes the app.
        guard awake else { return false }
        if overview {
            if let previous = trail.dropLast().last {
                fired = zip(trail, trail.dropFirst()).contains {
                    pair.converged(from: $0, via: previous) && pair.converged(from: $1, via: previous)
                }
            }
            // Still accept close palms raised together, without a preceding sweep.
            if pair.gap <= 2.2 {
                let since = closeSince ?? t
                closeSince = since
                if t - since >= 0.09 { fired = true }
            } else { closeSince = nil }
            if fired { settleUntil = t + 0.55 }
        } else {
            // Both hands must move out in the same short window. Confirm on a second frame.
            let spreading = pair.gap >= 2.6 && zip(trail, trail.dropFirst()).contains {
                pair.spread(from: $0) && pair.spread(from: $1)
            }
            fired = spreading && wasSpreading
            wasSpreading = spreading
        }
        return fired
    }
}
