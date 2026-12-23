import XCTest
@testable import MekaCore

final class CommandTests: XCTestCase {
    func testReadsSteps() {
        XCTAssertEqual(Commands.read("open Spotify\nminimize Chrome", said: "Open Spotify and minimize Chrome."), [Step(.open, "Spotify"), Step(.minimize, "Chrome")])
        XCTAssertEqual(Commands.read("close this window", said: "Close this window"), [Step(.close)])
        XCTAssertEqual(Commands.read("fullscreen", said: "Full screen"), [Step(.fullScreen)])
        XCTAssertEqual(Commands.read("mute volume", said: "Mute"), [Step(.mute)])
    }
    func testClosingAnAppQuitsItButItsWindowDoesNot() {
        XCTAssertEqual(Commands.read("close Discord", said: "Close Discord"), [Step(.quit, "Discord")])
        XCTAssertEqual(Commands.read("close Discord", said: "Close the Discord window"), [Step(.close, "Discord")])
    }
    func testRepairsWhatTheModelGetsWrong() {
        XCTAssertEqual(Commands.read("open newTab", said: "New tab."), [Step(.newTab)])
        XCTAssertEqual(Commands.read("open newWindow Chrome", said: "Open a new Chrome window"), [Step(.newWindow, "Chrome")])
        XCTAssertEqual(Commands.read("open website github.com", said: "Take me to github.com"), [Step(.website, "github.com")])
        XCTAssertEqual(Commands.read("open Twitter dot com", said: "Open Twitter dot com"), [Step(.website, "Twitter dot com")])
        XCTAssertEqual(Commands.read("close", said: "Close this tab"), [Step(.closeTab)])
        XCTAssertEqual(Commands.read("close", said: "Close this program"), [Step(.quit)])
        XCTAssertEqual(Commands.read("close", said: "Close this window with one tab"), [Step(.close)])
    }
    func testNothingIsClosedThatWasNotNamed() {
        XCTAssertEqual(Commands.read("quit Terminal", said: "Thank you."), [])
        XCTAssertEqual(Commands.read("quit Mail", said: "Delete all my emails"), [])
        XCTAssertEqual(Commands.read("quit Mail", said: "Delete my emails"), [])
        XCTAssertEqual(Commands.read("close\nclose", said: "Close everything"), [])
        XCTAssertEqual(Commands.read("quit Google Chrome", said: "Close chrome"), [Step(.quit, "Google Chrome")])
        XCTAssertEqual(Commands.read("quit Google Chrome", said: "Close Discord"), [])
        XCTAssertEqual(Commands.read("quit WhatsApp", said: "quit whats app"), [Step(.quit, "WhatsApp")])
    }
    func testOneUnclearPartStopsItAll() {
        for a in ["unknown", "open Mail\nunknown", "open", "", "Sure! I can help", "open A\nopen B\nopen C\nopen D\nopen E\nopen F\nopen G"] { XCTAssertEqual(Commands.read(a, said: "open a b c d e"), [], a) }
    }
    func testThingsInsideApps() {
        XCTAssertEqual(Commands.read("website instagram.com\ntask open my DMs, then the chat with Anna", said: "Go to Instagram, open my DMs and the chat with Anna"), [Step(.website, "instagram.com"), Step(.task, "open my DMs, then the chat with Anna")])
        XCTAssertFalse(Commands.simple([Step(.task, "open my DMs")]))
        XCTAssertEqual(Commands.read("close Google Chrome", said: "Close out all these Google Chrome windows"), [Step(.quit, "Google Chrome")])
    }
    func testPicksApps() {
        let apps = [["Visual Studio Code", "Code"], ["Google Chrome"], ["Ableton Live 12 Suite", "Live"], ["ChatGPT Classic"], ["ChatGPT"], ["Mail"], ["MeldaProduction"], ["superwhisper"], ["System Settings"]]
        for (said, want) in [("VS Code", 0), ("vs code", 0), ("chrome", 1), ("Ableton", 2), ("chat gpt", 4), ("Mail", 5), ("Super Whisper", 7), ("settings", 8)] { XCTAssertEqual(Commands.pick(said, from: apps), want, said) }
        for said in ["Photoshop", "", "me"] { XCTAssertNil(Commands.pick(said, from: apps), said) }
    }
    func testSaysWhatItWillDo() {
        XCTAssertEqual(Commands.describe([Step(.close), Step(.open, "Notes"), Step(.leftHalf), Step(.rightHalf, "Discord"), Step(.website, "reddit")], front: "Safari"),
                       ["Close the Safari window", "Open Notes", "Put Notes on the left", "Put Discord on the right", "Go to reddit.com"])
    }
    func testOnlyOneHarmlessStepGoesAheadByItself() {
        for s in [Step(.open, "Notes"), Step(.volumeUp), Step(.minimize)] { XCTAssertTrue(Commands.simple([s])) }
        for s in [[Step(.close)], [Step(.quit, "Notes")], [Step(.closeTab)], [Step(.open, "Notes"), Step(.mute)], []] { XCTAssertFalse(Commands.simple(s)) }
    }
    func testOnlyPlainPages() {
        XCTAssertEqual(Commands.page(Step(.website, "YouTube"))?.absoluteString, "https://youtube.com")
        XCTAssertEqual(Commands.page(Step(.website, "github dot com"))?.absoluteString, "https://github.com")
        XCTAssertEqual(Commands.page(Step(.website, "http://reddit.com/r/mac"))?.absoluteString, "https://reddit.com")
        XCTAssertEqual(Commands.page(Step(.search, "bread & butter"))?.absoluteString, "https://www.google.com/search?q=bread%20%26%20butter")
        XCTAssertNil(Commands.page(Step(.website, "file:///etc/passwd")))
        XCTAssertNil(Commands.page(Step(.website, "a@b")))
    }
    func testFindsTheHeart() {   // places as on the real page
        let side = Item("button", "Like 4", CGRect(x: 60, y: 487, width: 56, height: 51)), comment = Item("button", "Comment 30", CGRect(x: 1129, y: 706, width: 24, height: 44))
        func reel(_ w: String) -> [Item] { [Item("button", w + " 2,425", CGRect(x: 1124, y: 642, width: 33, height: 44)), Item("button", w, CGRect(x: 1128, y: 642, width: 25, height: 24))] }
        func at(_ x: [Item]) -> String? { Commands.heart(x).map { "\($0.at) \($0.liked)" } }
        XCTAssertEqual(at([side] + reel("Like") + [comment]), "2 false"); XCTAssertEqual(at(reel("Unlike") + [comment, side]), "1 true")
        XCTAssertNil(at([side, comment])); XCTAssertNil(at([side]))
    }
    func testFindsTheSpeaker() {
        let video = Item("button", "Audio is muted", CGRect(x: 596, y: 136, width: 502, height: 896)), before = Item("button", "Audio is muted", CGRect(x: 1054, y: 90, width: 28, height: 28))
        func at(_ x: [Item]) -> String? { Commands.speaker(x).map { "\($0.at) \($0.on)" } }
        for (w, on) in [("Audio is muted", false), ("Audio is playing", true)] { XCTAssertEqual(at([video, before, Item("button", w, CGRect(x: 1054, y: 988, width: 28, height: 28))]), "2 \(on)") }
        XCTAssertNil(at([video]))
    }
    func testReels() {
        XCTAssertEqual(Commands.read("reels", said: "Scroll some reels"), [Step(.reels)])
        XCTAssertEqual(Commands.read("larpOn\nwebsite instagram.com\nreels", said: "Engage LARP mode, go to Instagram and scroll reels"), [Step(.larpOn), Step(.reels)])
        XCTAssertEqual(Commands.read("reels", said: "Scroll YouTube shorts"), [])
        XCTAssertTrue(Commands.simple([Step(.reels)]))
    }
    func testLarpMode() {
        for said in ["Engage LARP mode.", "Turn on larp mode", "Okay, go into LARPA mode please", "Yo, can you engage LARP mode for me?", "Let's put my computer in LARP mode"] { XCTAssertEqual(Commands.larp(said, on: false), true, said) }
        for said in ["Disengage LARP mode.", "Turn off LARP mode", "exit larpmode"] { XCTAssertEqual(Commands.larp(said, on: true), false, said) }
        XCTAssertEqual(Commands.larp("LARP mode", on: true), false); XCTAssertEqual(Commands.larp("LARP mode", on: false), true)
        for said in ["Search for LARP mode", "Engage LARP mode and open Instagram", "Open Chrome", "Turn on dark mode", "larp"] { XCTAssertNil(Commands.larp(said, on: false), said) }
    }
}
