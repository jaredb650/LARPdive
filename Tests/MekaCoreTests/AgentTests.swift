import XCTest
@testable import MekaCore

final class AgentTests: XCTestCase {
    let items = [Item("link", "Messages"), Item("text box", "Search", isText: true), Item("button", "Send")]
    func read(_ s: String, _ goal: String = "find Anna Smith") -> Agent.Move? { Agent.read(s, items: items, goal: goal) }
    func testReadsMoves() {
        XCTAssertEqual(read("The inbox link is there.\nclick 1"), .click(0))
        XCTAssertEqual(read("type 2 Anna Smith"), .type(1, "Anna Smith"))
        XCTAssertEqual(read("scroll down 1"), .scroll(down: true, 0)); XCTAssertEqual(read("scroll up"), .scroll(down: false, nil))
        XCTAssertEqual(read("done"), .done); XCTAssertEqual(read("stuck no such person"), .stuck("no such person"))
        for bad in ["", "click", "click 9", "click 0", "type 1 Anna", "I think so"] { XCTAssertNil(read(bad), bad) }
    }
    func testOnlyTypesWhatWasSaid() { XCTAssertNil(read("type 2 my password is")) }
    func testAsksBeforeAnythingLasting() {
        for l in ["Send", "Post", "Delete chat", "Log out", "Buy now", "Follow", "Audio call"] { XCTAssertTrue(Agent.asks(l), l) }
        for l in ["Messages", "Home", "Posts", "Search", "Anna Smith Can you send me that file tomorrow? 2h"] { XCTAssertFalse(Agent.asks(l), l) }
        XCTAssertTrue(Agent.searches(items[1])); XCTAssertFalse(Agent.searches(Item("text box", "Message…"))); XCTAssertFalse(Agent.searches(nil))
    }
}
