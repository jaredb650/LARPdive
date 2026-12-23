import Foundation

public enum Shape: String { case none, palm, point, fist, pinch, phone }

public enum HandEvent: Equatable {
    case wake, sleep
    case circle                 // the open hand moved: read `aim` and `zoom`
    case lock                   // first fist: the circle stays, the reticle starts in its middle
    case reticle(P)             // from the middle of the locked circle; its edge is at length 1
    case click                  // a pinch, or a second fist. Everything is let go; the next thing to look for is an open hand
    case doubleClick            // pinched once more right after
    case cancel                 // the hand went away
    case drop                   // the hand left the circle: cancel, and wait for an open hand
    case scrollStart, scroll(P) // in picture heights moved
    case scrollEnd(P)           // same, per second
    case phone
}

/// Every threshold lives here. Distances are in picture heights unless noted, times in seconds.
public struct Tuning {
    /// The part of the camera picture that covers the whole screen. Hands get cut off nearer the edges.
    public var left = 0.39, right = 1.39, top = 0.25, bottom = 0.72
    /// The same for a fingertip. Nearly the whole picture; the bottom is cut because the hand under the finger must stay in view.
    public var tipLeft = 0.08, tipRight = 1.70, tipTop = 0.05, tipBottom = 0.75
    public func onScreen(tip p: P) -> P {
        P(min(1, max(0, (p.x - tipLeft) / (tipRight - tipLeft))), min(1, max(0, (p.y - tipTop) / (tipBottom - tipTop))))
    }
    /// Hand travel from the middle of the locked circle to its edge.
    public var fineTravel = 0.20
    /// How far out, in circle radiuses, the hand has left it. A little past the line, so things on the edge can be reached.
    public var edge = 1.15
    /// Hand width that gives a normal circle. Real hands measured 0.105 leaning back to 0.33 reaching in.
    public var normalHand = 0.18, minZoom = 0.35, maxZoom = 1.8
    public var fistBelow = 0.48, palmAbove = 0.72
    public var pinchOn = 0.22, pinchOff = 0.40
    /// In recordings, pinches that were not there lasted under 0.07 s and real ones over 0.1 s.
    /// `pinchNear`: thumb and finger this close are about to touch, so the aim is held still.
    public var pinchHold = 0.1, pinchNear = 0.55, doubleWithin = 0.7
    /// The thumb passes the finger as a fist opens; that is no pinch.
    public var pinchAfter = 0.15
    /// A quick first fist places the zone. A second fist still needs a deliberate hold to click.
    public var fistHold = 0.175, clickHold = 0.25
    /// The hand is still settling this long after it opens inside the locked circle.
    public var settle = 0.12
    public var shapeHold = 0.06, palmHold = 0.4, phoneHold = 0.4
    public var lostAfter = 0.3, fistLostAfter = 0.6, sleepAfter = 10.0
    /// Closing the hand while it drops away is leaving, not clicking. Hand widths a second.
    public var clickMaxSpeed = 4.5
    /// And how far, in circle radiuses, it may have moved since it began to close.
    public var clickDrift = 0.6
    public init() {}
}

/// Pure state machine: hand samples in, events out. It never reads a clock or touches the camera.
public final class Engine {
    public var tune = Tuning()
    public private(set) var awake = false, shape = Shape.none, locked = false
    /// Locked, and the hand has opened again to steer the reticle.
    public private(set) var aiming = false
    /// 0...1 across the screen.
    public private(set) var aim = P(0.5, 0.5)
    /// Circle size: bigger nearer the screen, smaller further away. The same distance always gives the same size.
    public private(set) var zoom = 1.0

    /// Where and how big the circle was when the first fist closed. The reticle and the click belong to this one.
    public private(set) var grab = (aim: P(0.5, 0.5), zoom: 1.0)

    /// 0...1 while a fist is being held but does not count yet.
    public private(set) var hold = 0.0
    private var closedAt: Double?, aimingFrom = 0.0

    private struct Moment { var t: Double, center: P, open: Double, aim: P, zoom: Double, fine: P, pinch: Double }
    private var trail: [Moment] = [], lastSeen = -1e9, scale = 0.0
    private var candidate = Shape.none, candidateSince = 0.0, shapeSince = 0.0, latched = false
    private var steady = Steady()
    /// After a pinch has clicked: waiting for the fingers to part, and for a second pinch.
    private var after: (t: Double, parted: Bool, twice: Bool, touched: Double?)?
    public var finishing: Bool { after != nil }
    private var fineFrom = P(0, 0), fine = P(0, 0), scrollFrom: P?

    public init() {}

    /// Both hands are busy with something else: let go of everything, but stay awake.
    public func rest(_ t: Double) -> [HandEvent] {
        var out = shape == .none ? [] : leave(t, to: .none)
        shape = .none; candidate = .none; forget(); lastSeen = t
        if !awake { awake = true; out.append(.wake) }
        return out
    }
    /// Start over: nothing is held and nothing is remembered, until the hand opens again.
    private func letGo() { locked = false; aiming = false; shape = .none; candidate = .none; forget() }
    private func forget() { trail = []; steady = Steady(); scale = 0; after = nil }

    public func tick(_ t: Double) -> [HandEvent] {
        var out: [HandEvent] = []
        if shape != .none, t - lastSeen > (locked ? tune.fistLostAfter : tune.lostAfter) {
            out += leave(t, to: .none)
            shape = .none; candidate = .none; forget()
        }
        if t - lastSeen > tune.lostAfter { after = nil }
        if awake, t - lastSeen > tune.sleepAfter { awake = false; out.append(.sleep) }
        return out
    }

    public func feed(_ h: Hand) -> [HandEvent] {
        guard let f = Features(h) else { return tick(h.t) }
        let t = h.t
        var out = tick(t)
        lastSeen = t
        let c = steady.next(f.center, t), ahead = steady.ahead
        if after != nil {
            if pinchedAgain(f.pinch, t) { out.append(.doubleClick) }
            if done { after = nil } else { return out }
        }

        let s = classify(f)
        if s != candidate { candidate = s; candidateSince = t }
        if locked, candidate == .pinch {
            if aiming, t - candidateSince >= tune.pinchHold, candidateSince - aimingFrom > tune.pinchAfter {
                let at = before { $0.pinch > tune.pinchNear }?.fine ?? fine, ok = speed() < tune.clickMaxSpeed
                letGo()
                if ok { after = (t, false, false, nil) }
                return out + (ok ? [.reticle(at), .click] : [.cancel])
            }
        } else if candidate != shape, t - candidateSince >= tune.shapeHold {
            out += leave(t, to: candidate)
            shape = candidate; shapeSince = candidateSince; latched = false
            out += enter(c)
        }

        // Do not finish a short grab during the debounce frames of a reopening hand.
        if let since = closedAt, locked || candidate == .fist {
            hold = min(1, (t - since) / (locked ? tune.clickHold : tune.fistHold))
            if hold >= 1 {
                closedAt = nil; hold = 0
                if locked {
                    let moved = ((c - fineFrom) * (1 / tune.fineTravel) - fine).len
                    let ok = moved < tune.clickDrift && speed() < tune.clickMaxSpeed
                    letGo()
                    return out + (ok ? [.reticle(fine), .click] : [.cancel])
                }
                locked = true; grab = (aim, zoom); fineFrom = c; fine = P(0, 0)
                out.append(.lock)
            }
        }
        func wake() { if !awake, t - shapeSince >= tune.palmHold { awake = true; out.append(.wake) } }
        if locked {
            let away = (c - fineFrom) * (1 / tune.fineTravel)
            if aiming, shape == .palm {
                if t - aimingFrom < tune.settle { fineFrom = c } else if f.openness > tune.palmAbove, f.pinch > tune.pinchNear { fine = (ahead - fineFrom) * (1 / tune.fineTravel) }   // starting to close: hold it still
            }
            if away.len > tune.edge, closedAt == nil { letGo(); return out + [.drop] }
        } else if shape == .palm {
            // Only an open hand has a steady size; a fist always looks smaller.
            scale = scale == 0 ? f.scale : scale + (f.scale - scale) * 0.12
            aim = P(min(1, max(0, (ahead.x - tune.left) / (tune.right - tune.left))), min(1, max(0, (ahead.y - tune.top) / (tune.bottom - tune.top))))
            zoom = min(tune.maxZoom, max(tune.minZoom, pow(scale / tune.normalHand, 1.4)))
            wake()
        }
        trail.append(Moment(t: t, center: c, open: f.openness, aim: aim, zoom: zoom, fine: fine, pinch: f.pinch))
        trail.removeAll { $0.t < t - 0.7 }
        guard awake else { return out }

        switch shape {
        case .palm where locked, .fist where locked: out.append(.reticle(fine))
        case .palm: out.append(.circle)
        case .phone where !latched && t - shapeSince >= tune.phoneHold: latched = true; out.append(.phone)
        case .pinch:
            if let from = scrollFrom { scrollFrom = c; if c != from { out.append(.scroll(c - from)) } }
        default: break
        }
        return out
    }

    /// Follows the fingers after a click until they are done. True when they touch a second time.
    private func pinchedAgain(_ pinch: Double, _ t: Double) -> Bool {
        guard var a = after else { return false }
        defer { after = a }
        if pinch > tune.pinchOff { a.parted = true; a.touched = nil }
        else if a.parted, !a.twice, t - a.t < tune.doubleWithin, pinch < tune.pinchOn {
            if a.touched == nil { a.touched = t }
            if t - a.touched! >= tune.shapeHold { a.twice = true; a.parted = false; return true }
        }
        return false
    }
    private var done: Bool { after.map { $0.parted && ($0.twice || lastSeen - $0.t > tune.doubleWithin) } ?? false }

    private func classify(_ f: Features) -> Shape {
        let folds = (1...3).filter { f.folded($0) }.count
        let was = shape == .pinch || locked && candidate == .pinch
        if f.pinch < (was ? tune.pinchOff : tune.pinchOn), was || (folds <= 1 && (!locked || aiming) && f.reach[0] > 0.4) { return .pinch }
        if !locked, !f.folded(3), f.straight[3] > 0.88, f.folded(1), f.folded(2), f.folded(0), f.thumbOut > 0.6 { return .phone }
        if !locked, f.pointing || shape == .point && f.points { return .point }
        if f.openness < tune.fistBelow { return .fist }
        if f.openness > tune.palmAbove { return .palm }
        return shape == .none ? .none : shape   // half open: keep what it was
    }

    /// The last moment before the hand started to change, so closing and opening never move the aim.
    private func before(_ test: (Moment) -> Bool) -> Moment? {
        guard let i = trail.lastIndex(where: test) else { return trail.first }
        return trail[max(0, i - 1)]
    }

    private func enter(_ c: P) -> [HandEvent] {
        scrollFrom = shape == .pinch ? c : nil
        guard awake else { return [] }
        if locked {
            if shape == .palm, !aiming { aiming = true; aimingFrom = trail.last?.t ?? shapeSince }
            if shape == .fist, aiming, let last = trail.last { closedAt = last.t; fine = before { $0.open > 0.78 }?.fine ?? fine }
            return []
        }
        if shape == .pinch { return [.scrollStart] }
        // A fist only counts when it started as an open hand: hands resting on a desk are half closed.
        if shape == .fist, let m = before({ $0.open > 0.78 }), m.open > 0.6 {
            aim = m.aim; zoom = m.zoom; closedAt = shapeSince
        }
        return []
    }

    private func leave(_ t: Double, to next: Shape) -> [HandEvent] {
        closedAt = nil; hold = 0
        guard awake else { return [] }
        if locked {
            if next == .palm || next == .fist { return [] }
            locked = false; aiming = false
            return [.cancel]
        }
        if shape == .pinch {
            // Speed before the fingers started to open, so letting go does not kick the page.
            let old = trail.filter { $0.t > t - 0.2 && $0.t <= t - 0.06 }
            guard next != .none, let a = old.first, let b = old.last, b.t - a.t > 0.04 else { return [.scrollEnd(P(0, 0))] }
            return [.scrollEnd((b.center - a.center) * (1 / (b.t - a.t)))]
        }
        return []
    }

    private func speed() -> Double {
        guard scale > 0, let b = trail.last, let a = trail.last(where: { $0.t <= b.t - 0.09 }) else { return 0 }
        return (b.center - a.center).len / (b.t - a.t) / scale
    }

}

/// One Euro filter: steady when slow, quick when fast.
struct Steady {
    private var at: P?, v = 0.0, last = 0.0, way = P(0, 0)
    /// Where the hand will be when this picture is on screen; the same place when it hardly moves.
    /// 40 ms measured on recordings: 40% closer to the hand while moving, and no worse at sudden stops. 60 ms and more shoots past them.
    private(set) var ahead = P(0, 0)
    mutating func next(_ p: P, _ t: Double) -> P {
        guard let s = at, t > last, t - last < 0.3 else { at = p; last = t; v = 0; way = P(0, 0); ahead = p; return p }
        let dt = t - last
        func k(_ hz: Double) -> Double { let r = 2 * .pi * hz * dt; return r / (r + 1) }
        v += ((p - s).len / dt - v) * k(1)
        let n = s + (p - s) * k(1.0 + 10 * v)
        way = way + ((n - s) * (1 / dt) - way) * k(8)
        ahead = n + way * (0.04 * min(1, max(0, (way.len - 0.05) / 0.25)))
        at = n; last = t
        return n
    }
}
