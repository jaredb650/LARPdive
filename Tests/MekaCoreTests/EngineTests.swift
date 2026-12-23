import XCTest
@testable import MekaCore

/// A made-up hand seen from the front. Finger value 1 is straight up, 0 is folded.
struct Pose { var open = 1.0, index: Double? = nil, little: Double? = nil, thumb = 0.8, pinch = false, x = 0.89, y = 0.5, size = 0.15 }

func hand(_ t: Double, _ p: Pose) -> Hand {
    let s = p.size
    var pts = [P](repeating: P(0, 0), count: 21)
    pts[0] = P(p.x, p.y + s * 1.1)
    for (n, k) in [5, 9, 13, 17].enumerated() {
        let open = n == 3 ? (p.little ?? p.open) : n == 0 ? (p.index ?? p.open) : p.open, len = s * (n == 3 ? 0.75 : 1.0) / 3
        pts[k] = P(p.x + (Double(n) - 1.5) / 3 * s, p.y)
        var at = pts[k], angle = 0.0
        for j in 1...3 {
            angle += (1 - open) * (j == 1 ? 0.3 : 1.35)
            at = at + P(sin(angle) * len * 0.4, -cos(angle) * len)
            pts[k + j] = at
        }
    }
    for j in 0..<4 { pts[1 + j] = pts[5] + P(-s * p.thumb * Double(j + 1) / 4, s * 0.1) }
    if p.pinch { pts[4] = pts[8] + P(0.05 * s, 0) }
    return Hand(t: t, pts: pts, conf: [Double](repeating: 0.9, count: 21))
}

final class Rig {
    let e = Engine(); var t = 0.0, log: [HandEvent] = []
    func run(_ secs: Double, fps: Double = 30, _ pose: (Double) -> Pose) {
        let n = max(1, Int(secs * fps))
        for i in 1...n { t += 1 / fps; log += e.feed(hand(t, pose(Double(i) / Double(n)))) }
    }
    func wake() { run(0.8) { _ in Pose() }; log = [] }
    var kinds: [HandEvent] { log.filter { if $0 == .circle { return false }; if case .reticle = $0 { return false }; if case .scroll = $0 { return false }; return true } }
    var fine: P { for e in log.reversed() { if case .reticle(let p) = e { return p } }; return P(9, 9) }
}

final class EngineTests: XCTestCase {
    func testAsleepUntilAnOpenHandIsHeld() {
        let r = Rig()
        r.run(1) { _ in Pose(open: 0) }
        XCTAssertEqual(r.log, [])
        r.run(0.6) { _ in Pose() }
        XCTAssertEqual(r.kinds, [.wake])
    }
    func testPalmFistPalmFistClicks() {
        for fps in [24.0, 30, 60] {
            let r = Rig(); r.wake()
            r.run(0.5, fps: fps) { _ in Pose(x: 1.0, y: 0.4) }
            let aim = r.e.aim
            // Closing and opening both drag the hand a little; neither may move anything.
            r.run(0.15, fps: fps) { Pose(open: 1 - $0, x: 1.0, y: 0.4 + 0.03 * $0) }; r.run(0.6, fps: fps) { _ in Pose(open: 0, x: 1.0, y: 0.43) }
            XCTAssertEqual(r.kinds, [.lock], "fps \(fps)"); XCTAssertLessThan((r.e.grab.aim - aim).len, 0.02); XCTAssertFalse(r.e.aiming)
            r.run(0.15, fps: fps) { Pose(open: $0, x: 1.0, y: 0.43 - 0.03 * $0) }; r.run(0.3, fps: fps) { _ in Pose(x: 1.0, y: 0.4) }
            XCTAssertTrue(r.e.aiming); XCTAssertLessThan(r.fine.len, 0.1, "fps \(fps)")
            r.run(0.4, fps: fps) { Pose(x: 1.0 + 0.1 * $0, y: 0.4) }; r.run(0.4, fps: fps) { _ in Pose(x: 1.1, y: 0.4) }
            let before = r.fine; XCTAssertEqual(before.x, 0.5, accuracy: 0.1); XCTAssertEqual(r.kinds, [.lock])
            r.run(0.15, fps: fps) { Pose(open: 1 - $0, x: 1.1, y: 0.4 + 0.03 * $0) }; r.run(0.6, fps: fps) { _ in Pose(open: 0, x: 1.1, y: 0.43) }
            XCTAssertEqual(r.kinds, [.lock, .click], "fps \(fps)"); XCTAssertLessThan((r.fine - before).len, 0.08, "fps \(fps)")
            XCTAssertLessThan((r.e.grab.aim - aim).len, 0.02)
            // Then nothing at all until the hand opens.
            r.log = []; r.run(1, fps: fps) { Pose(open: 0, x: 1.1 - 0.4 * $0) }; XCTAssertEqual(r.log, [])
            r.run(0.3, fps: fps) { _ in Pose() }; XCTAssertEqual(r.log.last, .circle); XCTAssertEqual(r.kinds, [])
        }
    }
    /// Locked, open again, reticle in the middle.
    func grabbed() -> Rig { let r = Rig(); r.wake(); r.run(0.15) { Pose(open: 1 - $0) }; r.run(0.6) { _ in Pose(open: 0) }; r.run(0.15) { Pose(open: $0) }; r.run(0.4) { _ in Pose() }; return r }
    func close(_ r: Rig, _ x: Double) { r.run(0.15) { Pose(open: 1 - $0, x: x) }; r.run(0.4) { _ in Pose(open: 0, x: x) } }
    func testAMisreadSecondFistDoesNotClick() {
        for secs in [0.07, 0.15, 0.2] {
            let r = grabbed(); r.run(secs) { _ in Pose(open: 0) }; r.run(0.5) { _ in Pose() }
            XCTAssertEqual(r.kinds, [.lock], "\(secs) s"); XCTAssertTrue(r.e.locked)
            close(r, 0.89); XCTAssertEqual(r.kinds, [.lock, .click])
        }
    }
    func testReopeningBeforeLockDoesNothing() {
        for secs in [0.07, 0.15, 0.17] { for fps in [24.0, 30, 60] {
            let r = Rig(); r.wake()
            r.run(0.5, fps: fps) { _ in Pose() }; r.run(secs, fps: fps) { _ in Pose(open: 0) }; r.run(0.5, fps: fps) { _ in Pose() }
            XCTAssertEqual(r.kinds, [], "\(secs) s at \(fps) fps"); XCTAssertEqual(r.e.hold, 0)
        } }
    }
    func testFirstFistLocksAt175msFromFirstSample() {
        for fps in [24.0, 30, 60] {
            let r = Rig(); r.wake()
            let start = r.t + 1 / fps
            for i in 0...Int(ceil(0.175 * fps)) {
                let elapsed = Double(i) / fps
                r.log += r.e.feed(hand(start + elapsed, Pose(open: 0)))
                if elapsed < 0.175 {
                    XCTAssertTrue(r.kinds.isEmpty)
                    if elapsed > 0.06 { XCTAssertEqual(r.e.hold, elapsed / 0.175, accuracy: 0.001) }
                } else {
                    XCTAssertEqual(r.kinds, [.lock])
                    XCTAssertEqual(r.e.hold, 0)
                }
            }
        }
    }
    func pinch(_ r: Rig, _ secs: Double, x: Double = 0.89) { r.run(secs) { _ in Pose(open: 0.95, pinch: true, x: x, y: 0.5) } }
    func testPinchInTheCircleClicksWhereItWasAimed() {
        for fps in [24.0, 30, 60] {
            let r = grabbed(); r.run(0.4, fps: fps) { Pose(x: 0.89 + 0.1 * $0) }; r.run(0.4, fps: fps) { _ in Pose(x: 0.99) }
            let aimed = r.fine; XCTAssertEqual(aimed.x, 0.5, accuracy: 0.1)
            r.run(0.2, fps: fps) { _ in Pose(open: 0.95, pinch: true, x: 1.0, y: 0.51) }
            XCTAssertEqual(r.kinds, [.lock, .click], "fps \(fps)"); XCTAssertLessThan((r.fine - aimed).len, 0.03)
            r.run(1, fps: fps) { _ in Pose(open: 0.95, pinch: true, x: 1.0, y: 0.51) }; XCTAssertEqual(r.kinds, [.lock, .click])   // holding it is one click, and no scrolling
            r.log = []; r.run(0.5, fps: fps) { _ in Pose() }; XCTAssertEqual(r.log.last, .circle); XCTAssertEqual(r.kinds, [])
        }
    }
    func testTwoPinchesAreADoubleClickAndALateOneIsNot() {
        let r = grabbed(); pinch(r, 0.17); r.run(0.13) { _ in Pose() }; pinch(r, 0.17); r.run(0.5) { _ in Pose() }
        XCTAssertEqual(r.kinds, [.lock, .click, .doubleClick])
        let l = grabbed(); pinch(l, 0.17); l.run(1) { _ in Pose() }; pinch(l, 0.2); XCTAssertEqual(l.kinds, [.lock, .click, .scrollStart])
        let once = grabbed(); pinch(once, 0.17); once.log += once.e.tick(once.t + 1); XCTAssertFalse(once.e.finishing)
    }
    func testPinchesThatAreNotThereDoNotClick() {
        for fps in [30.0, 60] {
            let r = grabbed(); r.run(0.067, fps: fps) { _ in Pose(open: 0.95, pinch: true) }; r.run(0.5, fps: fps) { _ in Pose() }
            XCTAssertEqual(r.kinds, [.lock]); XCTAssertTrue(r.e.locked)
        }
        // The thumb brushing past as the first fist opens.
        let o = Rig(); o.wake(); o.run(0.15) { Pose(open: 1 - $0) }; o.run(0.6) { _ in Pose(open: 0) }; o.run(0.1) { _ in Pose() }; pinch(o, 0.12); o.run(0.4) { _ in Pose() }
        XCTAssertEqual(o.kinds, [.lock])
    }
    func testLeavingTheCircleCancels() {
        let r = grabbed(); r.run(0.6) { Pose(x: 0.89 + 0.19 * $0) }; r.run(0.3) { _ in Pose(x: 1.08) }; XCTAssertEqual(r.kinds, [.lock])        // near the edge is fine
        r.run(0.3) { Pose(x: 1.08 + 0.07 * $0) }; r.run(0.3) { _ in Pose(x: 1.15) }; XCTAssertEqual(r.kinds, [.lock, .drop]); XCTAssertFalse(r.e.locked)
    }
    func testThrowingItOutDropsTheHandUntilAPalmFromEitherHand() {
        let r = grabbed()
        r.run(0.4) { Pose(x: 0.89 + 0.45 * $0) }
        XCTAssertEqual(r.kinds, [.lock, .drop]); XCTAssertFalse(r.e.locked); XCTAssertTrue(r.e.awake)
        let f = Rig(); f.wake(); f.run(0.15) { Pose(open: 1 - $0) }; f.run(0.6) { _ in Pose(open: 0) }; f.run(0.4) { Pose(open: 0, x: 0.89 + 0.45 * $0) }
        XCTAssertEqual(f.kinds, [.lock, .drop])                                               // still closed works too
        var c = HandChooser(); _ = c.choose([hand(0, Pose(open: 0, x: 1.3))]); c.release()
        let fist = hand(0.03, Pose(open: 0, x: 1.3)), other = hand(0.03, Pose(x: 0.5))
        XCTAssertNil(c.choose([fist]))
        XCTAssertEqual(c.choose([fist, other])?.pts[5].x, other.pts[5].x)
        XCTAssertEqual(c.choose([hand(0.06, Pose(open: 0, x: 1.3)), hand(0.06, Pose(open: 0, x: 0.5))])?.pts[5].x, other.pts[5].x)   // and it may close
    }
    func testAFingerSeenWhileGrabbingChangesNothing() {
        let r = Rig(); r.wake()
        for _ in 0..<2 {
            r.run(0.15) { _ in Pose(open: 0, index: 1) }; r.run(0.6) { _ in Pose(open: 0) }
            r.run(0.15) { _ in Pose(open: 0, index: 1) }; r.run(0.4) { _ in Pose() }
        }
        XCTAssertEqual(r.kinds, [.lock, .click])
    }
    /// Turns a hand around its knuckles, or squashes the pointing finger as when it is aimed at the camera.
    func turned(_ h: Hand, _ degrees: Double, finger: Double = 1) -> Hand {
        var h = h; let a = degrees * .pi / 180, o = h.pts[9]
        for i in 6...8 { h.pts[i] = h.pts[5] + (h.pts[i] - h.pts[5]) * finger }
        h.pts = h.pts.map { let d = $0 - o; return o + P(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)) }
        return h
    }
    /// As recorded: the folded fingers are straight and long in the picture, but hang down past the palm.
    func hanging(_ t: Double, _ p: Pose) -> Hand {
        var h = hand(t, p)
        for k in [9, 13, 17] { for j in 1...3 { h.pts[k + j] = h.pts[k] + P(0, p.size * 0.3 * Double(j)) } }
        return h
    }
    func testAFingerPointsWhicheverWayItIsTurned() {
        for make in [{ hand(0, $0) }, { self.hanging(0, $0) }] as [(Pose) -> Hand] { for size in [1, 0.5] { for a in stride(from: 0.0, to: 360, by: 30) {
            let f = Features(turned(make(Pose(open: 0, index: 1)), a, finger: size))!
            XCTAssertTrue(f.pointing, "\(a)° \(size)"); XCTAssertLessThan(f.openness, 0.6); XCTAssertFalse(f.flat)
        } } }
        for a in stride(from: 0.0, to: 360, by: 30) {
            let palm = Features(turned(hand(0, Pose()), a))!, fist = Features(turned(hand(0, Pose(open: 0)), a))!
            XCTAssertTrue(palm.flat); XCTAssertFalse(palm.pointing); XCTAssertFalse(fist.flat); XCTAssertFalse(fist.pointing, "\(a)°")
        }
    }
    /// Drives gesture mode: where the finger goes, and whether the other hand is open.
    final class Pen {
        var d = Stylus(), t = 0.0, out: [Stylus.Result] = [], x = 1.2, y = 0.5, wrong = false, n = 0, thumb = 0.3   // tucked in, as in a real fist
        func go(_ secs: Double, _ dx: Double = 0, _ dy: Double = 0, closed: Bool) {
            let c = max(1, Int(secs * 30)), x0 = x, y0 = y
            for i in 1...c {
                t += 1 / 30; n += 1; x = x0 + dx * Double(i) / Double(c); y = y0 + dy * Double(i) / Double(c)
                var hs = [hand(t, Pose(open: 0, index: 1, x: x, y: y)), hand(t, Pose(open: closed ? 0 : 1, thumb: closed ? thumb : 0.8, x: 0.4))]
                if wrong { if n % 3 == 0 { hs[0] = hand(t, Pose(open: 0.6, index: 1, x: x, y: y)) }; if n % 7 == 1 { hs[1] = hand(t, Pose(open: closed ? 1 : 0.6, x: 0.4)) }; if n % 5 == 0 { hs.remove(at: n / 5 % 2) } }
                if let r = d.feed(hs, t) { out.append(r) }
            }
        }
        func draw(_ dx: Double, _ dy: Double = 0, secs: Double = 0.4) { go(0.25, closed: true); go(secs, dx, dy, closed: true); go(0.2, closed: true); go(0.4, closed: false) }
    }
    func testTheFistRecordsAndTheFingerIsFreeInBetween() {
        for wrong in [false, true] {
            let p = Pen(); p.wrong = wrong; p.go(0.6, closed: false); XCTAssertTrue(p.d.active); XCTAssertFalse(p.d.recording)
            p.go(0.3, -0.4, closed: false); p.go(0.3, 0.4, closed: false); p.go(0.3, 0, -0.3, closed: false); p.go(0.3, 0, 0.3, closed: false)
            XCTAssertEqual(p.out, [], "nothing counts while the hand is open")
            p.draw(-0.35); XCTAssertEqual(p.out, [.swipe(.left)])
            p.go(0.3, 0.35, closed: false); XCTAssertEqual(p.out, [.swipe(.left)], "going back is nothing")
            p.draw(0.35); p.go(0.3, -0.35, closed: false); p.draw(0, -0.3); p.go(0.3, 0, 0.3, closed: false); p.draw(-0.35, secs: 1.5)   // slow is fine too
            XCTAssertEqual(p.out, [.swipe(.left), .swipe(.right), .swipe(.up), .swipe(.left)], "misread frames: \(wrong)")
        }
    }
    func testAFailedLineTypesNothing() {
        let p = Pen(); p.go(0.6, closed: false)
        p.draw(-0.1); p.go(0.3, 0.1, closed: false); XCTAssertEqual(p.out, [.unclear])                       // too short, then back to try again
        p.draw(-0.35); XCTAssertEqual(p.out, [.unclear, .swipe(.left)]); p.go(0.3, 0.35, closed: false)
        p.out = []; p.go(0.2, closed: true); p.go(0.3, -0.35, closed: true); p.go(0.3, 0.35, closed: true); p.go(0.4, closed: false); XCTAssertEqual(p.out, [.unclear])   // there and back
        p.out = []; p.draw(0, 0.3); XCTAssertEqual(p.out, [.swipe(.down)]); p.go(0.3, 0, -0.3, closed: false)
        p.out = []; p.draw(-0.25, -0.25); XCTAssertEqual(p.out, [.unclear])                                    // neither left nor up
        // Dropping both hands mid-line.
        p.out = []; p.go(0.3, -0.35, closed: true); for _ in 0..<30 { p.t += 1 / 30; if let r = p.d.feed([], p.t) { p.out.append(r) } }
        XCTAssertEqual(p.out, []); XCTAssertFalse(p.d.active); XCTAssertFalse(p.d.recording)
    }
    func testAPinchOfTheOtherHandClicksAtTheFinger() {
        let p = Pen(); p.go(0.6, closed: false)
        func pinch(_ secs: Double, open: Double = 0.9, slip: Double = 0) {
            for i in 0..<max(1, Int((secs * 30).rounded())) { p.t += 1 / 30; if let r = p.d.feed([hand(p.t, Pose(open: 0, index: 1, x: p.x + slip * Double(i), y: p.y)), hand(p.t, Pose(open: open, pinch: true, x: 0.4))], p.t) { p.out.append(r) } }
        }
        p.go(0.5, -0.2, closed: false); let tip = p.d.tip
        pinch(0.5, slip: 0.004)
        guard case .click(let at)? = p.out.first, p.out.count == 1 else { return XCTFail("\(p.out)") }
        XCTAssertLessThan((at - tip).len, 0.012, "where it pointed when the touch began"); XCTAssertFalse(p.d.recording)
        p.go(0.2, closed: false); pinch(0.3); XCTAssertEqual(p.out.count, 2, "again")
        p.out = []; p.go(0.3, closed: false); pinch(0.05); p.go(0.3, closed: false); XCTAssertEqual(p.out, [], "too short to be real")
        p.go(0.25, closed: true); pinch(0.3, open: 0); XCTAssertTrue(p.d.recording); p.go(0.4, -0.35, closed: true); p.go(0.2, closed: true); p.go(0.4, closed: false)
        XCTAssertEqual(p.out, [.swipe(.left)], "a fist with the thumb on the finger still draws")
    }
    func testOnlyAFistThatIsMeantDraws() {
        let p = Pen(); p.go(0.6, closed: false)
        p.thumb = 1.3; p.go(0.2, closed: true); p.go(0.4, -0.35, closed: true); XCTAssertFalse(p.d.recording, "a half closed hand, thumb far out"); p.go(0.4, 0.35, closed: false)
        p.thumb = 0.3; p.go(0.13, closed: true); p.go(0.4, closed: false); XCTAssertEqual(p.out, [], "closed for a moment")
        p.go(0.6, closed: true); XCTAssertTrue(p.d.recording); p.go(0.4, closed: false); XCTAssertEqual(p.out, [], "the finger did not move")
        for _ in 0..<6 { p.t += 1 / 30; if let r = p.d.feed([hand(p.t, Pose(open: 0, index: 1, x: p.x, y: p.y)), hand(p.t, Pose(open: 0.9, pinch: true, x: 0.4))], p.t) { p.out.append(r) } }
        XCTAssertEqual(p.out.count, 1); p.out = []
        p.go(0.4, -0.35, closed: true); p.go(0.4, 0.35, closed: false); XCTAssertEqual(p.out, [], "right after a click")
        p.go(0.5, closed: false); p.draw(-0.14); XCTAssertEqual(p.out, [.swipe(.left)], "a short one is enough")
    }
    func testThePointerLooksAheadButNotPastAStop() {
        var s = Steady(), t = 0.0, x = 0.0
        for _ in 0..<30 { t += 1 / 30; x += 0.5 / 30; _ = s.next(P(x, 0), t) }
        XCTAssertEqual(s.ahead.x, x, accuracy: 0.02, "moving: by the hand, not behind it")
        for _ in 0..<15 { t += 1 / 30; _ = s.next(P(x, 0), t); XCTAssertLessThan(s.ahead.x, x + 0.02) }
        XCTAssertEqual(s.ahead.x, x, accuracy: 0.003)
    }
    func testAPointingFingerSnapsToNothing() {
        var k = Picker(); let button = Target(rect: CGRect(x: 100, y: 100, width: 80, height: 30)), delete = Target(rect: CGRect(x: 200, y: 100, width: 80, height: 30), risky: true)
        k.exact([button, delete], at: CGPoint(x: 140, y: 110)); XCTAssertNil(k.pick)
        k.exact([button, delete], at: CGPoint(x: 190, y: 110)); XCTAssertNil(k.pick, "next to it is not on it")
        k.exact([button, delete], at: CGPoint(x: 240, y: 110)); XCTAssertEqual(k.pick, delete)
    }
    func testAPinchOfThePointingHandDragsTheScreen() {
        for wrong in [false, true] {
            let p = Pen(); p.go(0.6, closed: false)
            func pull(_ secs: Double, _ dx: Double, palm: Bool = true) {
                let n = Int((secs * 30).rounded()), x0 = p.x
                for i in 1...n {
                    p.t += 1 / 30; p.x = x0 + dx * Double(i) / Double(n)
                    var hs = [hand(p.t, Pose(open: 0, index: 0.8, pinch: !(wrong && i % 5 == 0), x: p.x))]; if palm { hs.append(hand(p.t, Pose(x: 0.4))) }
                    if let r = p.d.feed(hs, p.t) { p.out.append(r) }
                }
            }
            func far() -> Double { for r in p.out.reversed() { if case .drag(let d) = r { return d } }; return 0 }
            func drops() -> [Double] { p.out.compactMap { if case .drop(let v) = $0 { return v }; return nil } }
            pull(0.3, 0); XCTAssertEqual(far(), 0, accuracy: 0.02); XCTAssertTrue(p.d.dragging)
            pull(0.6, -0.24); pull(0.4, 0); XCTAssertEqual(far(), -0.8, accuracy: 0.1); XCTAssertEqual(drops(), [])
            p.go(0.4, closed: false); XCTAssertEqual(drops().count, 1); XCTAssertEqual(drops()[0], 0, accuracy: 0.6, "held still before letting go"); XCTAssertFalse(p.d.dragging)
            p.out = []; pull(0.2, 0); pull(0.2, 0.15); p.go(0.4, closed: false); XCTAssertEqual(drops().count, 1); XCTAssertGreaterThan(drops()[0], 1.5, "a flick")
            XCTAssertEqual(p.out.filter { if case .drag = $0 { return false }; if case .drop = $0 { return false }; return true }, [], "never a click or a swipe")
            p.out = []; p.draw(-0.35); XCTAssertEqual(p.out, [.swipe(.left)], "drawing still works after"); p.go(0.3, 0.35, closed: false)
            p.out = []; pull(0.3, 0.1); for _ in 0..<30 { p.t += 1 / 30; if let r = p.d.feed([], p.t) { p.out.append(r) } }
            XCTAssertEqual(drops(), [0], "both hands gone lets go gently"); XCTAssertFalse(p.d.active)
        }
    }
    func testAFingerAloneDoesNothing() {
        let r = Rig(); r.wake(); r.run(0.6) { _ in Pose(open: 0, index: 1, x: 1.2) }; r.run(0.25) { Pose(open: 0, index: 1, x: 1.2 - 0.5 * $0) }; r.run(0.4) { _ in Pose(open: 0, x: 0.7) }
        XCTAssertEqual(r.log.filter { $0 != .circle }, [])
    }
    func testAPalmAndAHangingFingerIsGestureModeAndTwoPalmsAreNot() {
        var b = BothHands(), d = Stylus(), t = 0.0, fired = 0
        for _ in 0..<90 { t += 1 / 30; let hs = [hand(t, Pose(x: 0.5)), hanging(t, Pose(open: 0, index: 1, x: 1.2))]; XCTAssertFalse(b.feed(hs, t)); _ = d.feed(hs, t) }
        XCTAssertTrue(d.active)
        for _ in 0..<30 { t += 1 / 30; let hs = [hand(t, Pose(x: 0.5)), hand(t, Pose(x: 1.2))]; if b.feed(hs, t) { fired += 1 }; _ = d.feed(hs, t) }
        XCTAssertFalse(d.active); XCTAssertEqual(fired, 0)
    }
    func testRestingKeepsItAwakeWithoutClicking() {
        let r = grabbed(); r.log += r.e.rest(r.t + 0.03); XCTAssertEqual(r.kinds, [.lock, .cancel]); XCTAssertEqual(r.e.shape, .none)
        r.log += r.e.rest(r.t + 20) + r.e.tick(r.t + 21); XCTAssertTrue(r.e.awake)
    }
    func testDroppingOrLosingTheHandDoesNotClick() {
        let r = grabbed(); r.log += r.e.tick(r.t + 1); XCTAssertEqual(r.kinds, [.lock, .cancel])
        let d = grabbed(); d.run(0.3) { Pose(open: max(0, 1 - $0 * 2), y: 0.5 + 0.4 * $0) }; d.run(0.3) { _ in Pose(open: 0, y: 0.9) }
        XCTAssertFalse(d.kinds.contains(.click))
    }
    func testNearerHandMakesABiggerCircleWhereverItWoke() {
        for woke in [0.11, 0.18, 0.3] {
            let r = Rig(); r.run(0.8) { _ in Pose(size: woke) }
            var sizes: [Double] = []
            for s in [0.11, 0.14, 0.18, 0.22, 0.26] { r.run(1.5) { _ in Pose(size: s) }; sizes.append(r.e.zoom) }
            XCTAssertEqual(sizes[2], 1, accuracy: 0.05, "woke at \(woke)")
            XCTAssertLessThan(sizes[0], 0.55); XCTAssertGreaterThan(sizes[4], 1.5)
            for (a, b) in zip(sizes, sizes.dropFirst()) { XCTAssertGreaterThan(b, a * 1.15) }   // no flat, stuck stretches
        }
    }
    func testWholeScreenIsInReach() {
        let r = Rig(); r.wake()
        r.run(1) { _ in Pose(x: 0.38, y: 0.24) }; XCTAssertLessThan(r.e.aim.len, 0.03)
        r.run(1) { _ in Pose(x: 1.4, y: 0.73) }; XCTAssertLessThan((r.e.aim - P(1, 1)).len, 0.03)
    }
    func testPinchScrollsAndPhoneTalksWithoutClicking() {
        let r = Rig(); r.wake()
        r.run(0.2) { _ in Pose(open: 0.9, pinch: true) }; r.run(0.4) { Pose(open: 0.9, pinch: true, y: 0.5 - 0.15 * $0) }; r.run(0.2) { _ in Pose(y: 0.35) }
        XCTAssertEqual(r.kinds.first, .scrollStart)
        guard case .scrollEnd(let v)? = r.kinds.last else { return XCTFail("\(r.kinds)") }
        XCTAssertLessThan(v.y, 0)
        r.log = []
        r.run(0.15) { Pose(open: 1 - $0, little: 1, thumb: 0.9) }; r.run(0.7) { _ in Pose(open: 0, little: 1, thumb: 0.9) }; r.run(0.3) { _ in Pose() }
        XCTAssertEqual(r.kinds.filter { $0 == .phone }.count, 1); XCTAssertFalse(r.kinds.contains(.click))
    }
    func testFollowsOneHand() {
        var c = HandChooser()
        XCTAssertNotNil(c.choose([hand(0, Pose(x: 0.4))]))
        let both = [hand(0.03, Pose(x: 1.3, y: 0.3)), hand(0.03, Pose(x: 0.42))]
        XCTAssertEqual(c.choose(both)?.pts[5].x, both[1].pts[5].x)
        XCTAssertNil(c.choose([hand(0.06, Pose(x: 1.3, y: 0.3))])); XCTAssertNotNil(c.choose([hand(0.9, Pose(x: 1.3, y: 0.3))]))
    }
    func testSpreadThenBringTogetherWithoutLoweringHands() {
        for fps in [24.0, 30, 60] {
            for size in [0.11, 0.18, 0.26] {
                var b = BothHands(), t = 0.0, overview = false, changes: [Bool] = []
                func move(_ from: Double, _ to: Double, _ seconds: Double) {
                    let count = Int(seconds * fps)
                    for i in 1...count {
                        t += 1 / fps
                        let half = size * (from + (to - from) * Double(i) / Double(count)) / 2
                        let l = hand(t, Pose(x: 0.89 - half, size: size)), r = hand(t, Pose(x: 0.89 + half, size: size))
                        if b.feed(i.isMultiple(of: 2) ? [l, r] : [r, l], t, overview: overview) {
                            overview.toggle(); changes.append(overview)
                        }
                    }
                }
                move(1.5, 1.5, 1.5); XCTAssertEqual(changes, [])
                move(1.5, 3.6, 0.35); XCTAssertEqual(changes, [true])
                move(3.6, 3.6, 1); move(3.6, 2.4, 0.3); move(2.4, 2.4, 0.5)
                XCTAssertEqual(changes, [true], "still apart")
                move(2.4, 1.5, 0.25); move(1.5, 1.5, 1)
                XCTAssertEqual(changes, [true, false])
                move(1.5, 4, 0.3); XCTAssertEqual(changes, [true, false, true])
                t += 1 // lower hands, then show two close palms again
                move(1.5, 1.5, 0.4); XCTAssertEqual(changes, [true, false, true, false])
            }
        }
    }

    func testSpreadWhileWakingOnlyFiresOnceAwake() {
        var b = BothHands(), events: [Int] = []
        for i in 0...30 {
            let t = Double(i) / 30, half = 0.12 + min(0.2, t)
            let pair = [hand(t, Pose(x: 0.89 - half)), hand(t, Pose(x: 0.89 + half))]
            if b.feed(pair, t, awake: i >= 13) { events.append(i) }
        }
        XCTAssertEqual(events, [14])
    }

    func testTwoPalmsNeedRealOutwardMotion() {
        func check(_ poses: (Double) -> (Pose, Pose)) {
            var b = BothHands()
            for i in 0...60 {
                let t = Double(i) / 30, (l, r) = poses(min(1, t / 0.4))
                XCTAssertFalse(b.feed([hand(t,l), hand(t,r)], t))
            }
        }
        check { _ in (Pose(x: 0.5), Pose(x: 1.3)) } // already wide
        check { (Pose(x: 0.5 + 0.3 * $0), Pose(x: 1.0 + 0.3 * $0)) } // pan
        check { (Pose(x: 0.6), Pose(x: 0.9 + 0.45 * $0)) } // one hand
        check { (Pose(x: 0.7 - 0.03 * $0), Pose(x: 1.0 + 0.03 * $0)) } // drift
        check { (Pose(x: 0.7 - 0.2 * $0, y: 0.7 - 0.4 * $0), Pose(x: 1 + 0.2 * $0, y: 0.7 - 0.4 * $0)) }
        check { (Pose(x: 0.7 - 0.2 * $0), Pose(pinch: true, x: 1 + 0.2 * $0)) }
        check { (Pose(x: 0.7 - 0.2 * $0), Pose(open: 0, x: 1 + 0.2 * $0)) }
        check { (Pose(x: 0.7 - 0.2 * $0), Pose(open: 0, index: 1, x: 1 + 0.2 * $0)) }
    }

    func testSpreadCannotBridgeGestureModeOrTrackingLoss() {
        for interruption in [0, 1, 2] {
            var b = BothHands()
            for i in 0...40 {
                let t = Double(i) / 30, gap = i < 10 ? 0.14 : 0.36
                var hands = [hand(t, Pose(x: 0.89 - gap)), hand(t, Pose(x: 0.89 + gap))]
                let interrupted = (10...15).contains(i)
                if interrupted && interruption == 0 { hands = [] }
                if interrupted && interruption == 1 { hands[0] = hand(t, Pose(open: 0, index: 1)) }
                XCTAssertFalse(b.feed(hands, t, enabled: !(interrupted && interruption == 2)))
            }
        }
    }

    func testInwardSweepClosesBeforePalmsOverlapAndReleaseDoesNotReopen() {
        for fps in [24.0, 30, 60] {
            var b = BothHands(), changes: [Bool] = [], overview = true
            for i in 0...Int(fps * 1.2) {
                let t = Double(i) / fps
                // A fast inward sweep stops short of touching. The hands then spring apart.
                let half = 0.21 + min(0.35, abs(t - 0.3) * 1.8)
                let hs = [hand(t, Pose(x: 0.89 - half)), hand(t, Pose(x: 0.89 + half))]
                if b.feed(hs, t, overview: overview) {
                    overview.toggle(); changes.append(overview)
                }
            }
            XCTAssertEqual(changes, [false], "fps \(fps)")
        }
    }

    func testFastCloseToleratesOcclusionAtContact() {
        var b = BothHands()
        let halfWidths = [0.65, 0.6, 0.55, 0.43, 0.30, 0.25, 0.21]
        for (i, half) in halfWidths.enumerated() {
            let t = Double(i) / 30
            var hs = [hand(t, Pose(x: 0.89 - half)), hand(t, Pose(pinch: i == 4, x: 0.89 + half))]
            if i == 5 { hs.removeLast() }
            XCTAssertEqual(b.feed(hs, t, overview: true), i == 6)
        }
    }

    func testCloseHoldIsBriefButOneHandMovingInDoesNotCountAsASweep() {
        var b = BothHands()
        for i in 0...20 {
            let t = Double(i) / 30, x = max(0.95, 1.4 - 0.06 * Double(i))
            let hs = [hand(t, Pose(x: 0.55)), hand(t, Pose(x: x))]
            XCTAssertFalse(b.feed(hs, t, overview: true))
        }
        for i in 21...24 {
            let t = Double(i) / 30
            let hs = [hand(t, Pose(x: 0.55)), hand(t, Pose(x: 0.87))]
            XCTAssertEqual(b.feed(hs, t, overview: true), i == 24)
        }
    }

    func testCloseNeedsDistinctOpenPalms() {
        for other in [Pose(x: 0.75), Pose(pinch: true, x: 0.94), Pose(open: 0, x: 0.94)] {
            var b = BothHands()
            for i in 0...30 {
                let t = Double(i) / 30
                XCTAssertFalse(b.feed([hand(t, Pose(x: 0.7)), hand(t, other)], t, overview: true))
            }
        }
    }
    func testSleepsWithoutAHand() { let r = Rig(); r.wake(); XCTAssertEqual(r.e.tick(r.t + 11), [.sleep]) }
}

final class PickerTests: XCTestCase {
    let row = (0..<4).map { Target(rect: CGRect(x: 100 + $0 * 80, y: 100, width: 60, height: 30)) }
    func testNearestWithoutFlickerAndNothingFarAway() {
        var p = Picker(); p.update(row, at: CGPoint(x: 135, y: 118)); XCTAssertEqual(p.pick, row[0])
        p.update(row, at: CGPoint(x: 171, y: 115)); XCTAssertEqual(p.pick, row[0])      // a hair past the middle of the gap
        p.update(row, at: CGPoint(x: 200, y: 115)); XCTAssertEqual(p.pick, row[1])
        p.update(row, at: CGPoint(x: 200, y: 300)); XCTAssertNil(p.pick)
    }
    func testButtonInsideABoxAndBoxAwayFromTheButton() {
        let box = Target(rect: CGRect(x: 0, y: 0, width: 600, height: 80), isText: true), send = Target(rect: CGRect(x: 550, y: 25, width: 30, height: 30))
        var p = Picker(); p.update([box, send], at: CGPoint(x: 560, y: 42)); XCTAssertEqual(p.pick, send)
        p.clear(); p.update([box, send], at: CGPoint(x: 515, y: 42)); XCTAssertEqual(p.pick, box)
    }
    func testClickPointAndRisk() {
        XCTAssertEqual(Picker.clickPoint(CGRect(x: 0, y: 0, width: 600, height: 40), CGPoint(x: 900, y: 0)), CGPoint(x: 580, y: 20))
        XCTAssertTrue(isRisky("Delete file…")); XCTAssertFalse(isRisky("Border style"))
    }
}
