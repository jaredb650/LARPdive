import XCTest
@testable import MekaCore

final class ThumbTests: XCTestCase {
    /// A fist with the thumb pointing up (1), down (-1), or lying across it (0).
    func fist(_ t: Double, thumb: Double) -> Hand {
        var h = hand(t, Pose(open: 0)); let s = 0.15
        for j in 0..<4 { h.pts[1 + j] = P(0.80, 0.55 - thumb * s * (0.35 + 0.35 * Double(j)) - (thumb < 0 ? -0.05 : 0)) }
        return h
    }
    func testReadsThumbs() {
        XCTAssertEqual(Thumb.read(fist(0, thumb: 1)), true)
        XCTAssertEqual(Thumb.read(fist(0, thumb: -1)), false)
        for other in [fist(0, thumb: 0), hand(0, Pose()), hand(0, Pose(open: 0)), hand(0, Pose(open: 0, index: 1)), hand(0, Pose(open: 0, little: 1))] { XCTAssertNil(Thumb.read(other)) }
    }
    func answer(_ secs: Double, _ hands: (Double) -> [Hand]) -> Bool? {
        var th = Thumb(); for i in 0..<Int(secs * 30) { let t = Double(i) / 30; if let a = th.feed(hands(t), t) { return a } }; return nil
    }
    func testReelSigns() {
        var s = ReelSigns(), t = 0.0
        func hold(_ secs: Double, _ h: (Double) -> [Hand]) -> [ReelSigns.Sign] { (0..<Int(secs * 30)).compactMap { _ in t += 1 / 30; return s.feed(h(t), t) } }
        let up = { [self.fist($0, thumb: 1)] }, down = { [self.fist($0, thumb: -1)] }, away = { (_: Double) in [Hand]() }
        XCTAssertEqual(hold(2, up), [])   // still the thumb that said yes to the command
        XCTAssertEqual(hold(0.5, away), [])
        XCTAssertEqual(hold(3, up), [.like])
        XCTAssertEqual(hold(3, down), [.skip])
        XCTAssertEqual(hold(0.5, away) + hold(1, down) + hold(0.5, away) + hold(1, down), [.skip, .skip])
        XCTAssertEqual(hold(0.5, away) + hold(0.3, up), []); XCTAssertTrue(s.pending)
        XCTAssertEqual(hold(1, up), [.like]); XCTAssertFalse(s.pending)
    }
    func testOnlyAPalmThatClosesStopsReels() {
        func run(_ parts: (Double, (Double) -> [Hand])...) -> [ReelSigns.Sign] { var s = ReelSigns(), t = 0.0; return parts.flatMap { p in (0..<Int(p.0 * 30)).compactMap { _ in t += 1 / 30; return s.feed(p.1(t), t) } } }
        let palm = { [hand($0, Pose())] }, shut = { [hand($0, Pose(open: 0))] }, up = { [self.fist($0, thumb: 1)] }, down = { [self.fist($0, thumb: -1)] }, away = { (_: Double) in [Hand]() }
        XCTAssertEqual(run((0.5, palm), (1, shut)), [.stop])
        XCTAssertEqual(run((0.5, palm), (0.3, shut), (0.07, away), (0.4, shut)), [.stop])
        XCTAssertEqual(run((2, shut)), [])
        XCTAssertEqual(run((0.5, palm), (0.5, shut), (1, up)), [.like])   // a hand that closes into a thumb
        XCTAssertEqual(run((0.5, palm), (0.2, shut), (1, down)), [.skip])
        XCTAssertEqual(run((0.3, away), (1, up), (0.3, shut), (1, down), (1, shut)), [.like, .skip])
        XCTAssertEqual(run((0.5, palm), (1, away), (1, shut)), [])
        XCTAssertEqual(run((0.5, palm), (1, { [hand($0, Pose()), hand($0, Pose(open: 0, x: 0.4))] })), [])   // the other hand's fist
    }
    func testThumbDownIsEscapeAndTwiceClears() {
        func run(_ parts: (Double, (Double) -> [Hand])...) -> [Nope.Sign] { var n = Nope(), t = 0.0; return parts.flatMap { p in (0..<Int(p.0 * 30)).compactMap { _ in t += 1 / 30; return n.feed(p.1(t), t) } } }
        let up = { [self.fist($0, thumb: 1)] }, down = { [self.fist($0, thumb: -1)] }, shut = { [hand($0, Pose(open: 0))] }, away = { (_: Double) in [Hand]() }
        XCTAssertEqual(run((0.3, away), (5, down)), [.once])
        XCTAssertEqual(run((0.3, away), (3, down), (0.5, shut), (3, down)), [.once, .twice])   // however long each is held
        XCTAssertEqual(run((0.3, away), (1, down), (2, away), (1, down)), [.once, .once])
        XCTAssertEqual(run((0.3, away), (1, down), (0.5, away), (1, down), (0.5, away), (1, down)), [.once, .twice, .once])
        XCTAssertEqual(run((3, down), (0.5, away), (1, down)), [.once])   // the first one said no to a card
        XCTAssertEqual(run((0.3, away), (3, up), (0.5, away), (3, shut), (0.3, down), (1, away)), [])
    }
    func testHasToBeHeld() {
        XCTAssertEqual(answer(0.7) { [self.fist($0, thumb: 1)] }, true)
        XCTAssertEqual(answer(0.7) { [self.fist($0, thumb: -1)] }, false)
        XCTAssertNil(answer(0.4) { [self.fist($0, thumb: 1)] })
        XCTAssertEqual(answer(0.7) { Int(($0 * 30).rounded()) == 6 ? [] : [self.fist($0, thumb: 1)] }, true)   // one dropped picture
        XCTAssertNil(answer(3) { [self.fist($0, thumb: Int($0 / 0.3) % 2 == 0 ? 1 : -1)] })
        XCTAssertNil(answer(3) { [self.fist($0, thumb: 1), self.fist($0, thumb: -1)] })
    }
}
