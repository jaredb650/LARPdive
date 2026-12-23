import AppKit
import Carbon.HIToolbox
import MekaCore

/// Turns spoken words into things done, with two models on this Mac: a small one, and a big one for what the small one is not sure of.
@MainActor final class Commander {
    nonisolated(unsafe) private let actions: Actions
    private var small: Brain?, big: Brain?
    private let screen: ScreenReader
    /// Set to stop a task between two moves: by a thumb down, or by touching the mouse or keyboard.
    var stopped = false
    private(set) var working = false, reeling = false
    /// While Reels scrolls: what the hand asked for, and whether it is still making up its mind.
    var sign: ReelSigns.Sign?, pending = false
    /// Says what is being done, and asks before anything that cannot be taken back.
    var tell: (String) -> Void = { print($0) }, allow: (String) async -> Bool = { _ in false }, larp: (Bool) -> Void = { print("LARP mode", $0) }, flash: (CGPoint) -> Void = { _ in }
    nonisolated init(_ actions: Actions, _ screen: ScreenReader = ScreenReader()) { self.actions = actions; self.screen = screen }

    /// Loads whichever model is not loaded: about 3 seconds and, for both, 36 GB of memory.
    func prepare() {
        let names = Set(installed().map(title)).sorted { $0.lowercased() < $1.lowercased() }
        if small?.running != true { small = Brain("qwen3.5-4b", apps: names) }
        if big?.running != true { big = Brain("qwen4-chiseled", apps: names) }
    }
    func stop() { small?.stop(); big?.stop(); small = nil; big = nil }

    func plan(_ said: String) async throws -> [Step] {
        prepare()
        guard let small, let big else { return [] }
        let quick = try await small.ask(said), steps = Commands.read(quick.answer, said: said)
        // 0.8 measured on 152 commands: about half stay with the small model, and its wrong answers mostly go up.
        if quick.sure >= 0.8, !steps.isEmpty { return steps }
        return Commands.read(try await big.ask(said).answer, said: said)
    }

    /// What was understood, to be shown before any of it is done.
    struct Plan { let said: String, steps: [Step], lines: [String], front: NSRunningApplication?; var simple: Bool { Commands.simple(steps) } }
    /// Seconds a simple command is shown before it goes ahead.
    nonisolated static let wait = 2.0
    enum Reply { case ask(Plan), say(String) }
    func understand(_ said: String) async -> Reply {
        let front = NSWorkspace.shared.frontmostApplication
        guard var steps = try? await plan(said) else { return .say("The voice model didn't answer. Try again") }
        guard !steps.isEmpty else { return .say("Can't do that one: “\(said.prefix(50))”") }
        // Name the very app that will be used, so a wrong guess shows.
        let apps = installed().map(title)
        for i in steps.indices where !steps[i].target.isEmpty && ![.website, .search, .task].contains(steps[i].action) {
            if let a = Commands.pick(steps[i].target, from: apps.map { [$0] }) { steps[i].target = apps[a] }
            else if steps[i].action == .open {
                guard Commands.sites.contains(steps[i].target.lowercased()) else { return .say("No app called \(steps[i].target)") }
                steps[i].action = .website
            }
        }
        return .ask(Plan(said: said, steps: steps, lines: Commands.describe(steps, front: front.map(name) ?? "the app in front"), front: front))
    }

    /// Does it all and says what happened. Stops at the first thing that fails.
    func run(_ plan: Plan) async -> String {
        var done: [String] = [], current = plan.front
        stopped = false
        for s in plan.steps {
            if stopped { done.append("Stopped"); break }
            if s.action == .open {
                guard let app = await open(s.target) else { return "Couldn't open \(s.target)" }
                current = app; done.append("Opened \(name(app))"); continue
            }
            if s.action == .website || s.action == .search {
                guard let url = Commands.page(s), NSWorkspace.shared.open(url) else { return "Couldn't open \(s.target)" }
                done.append(s.target); continue
            }
            if s.action == .larpOn || s.action == .larpOff { larp(s.action == .larpOn); done.append("LARP mode \(s.action == .larpOn ? "engaged" : "off")"); continue }
            if s.action == .reels {
                let (ok, word) = await reels()
                done.append(word); if !ok { break }
                continue
            }
            if s.action == .task {
                let (ok, word) = await work(s.target)
                done.append(word); if !ok { break }
                current = NSWorkspace.shared.frontmostApplication; continue
            }
            var app = current
            if !s.target.isEmpty, [.leftHalf, .rightHalf, .maximize, .fullScreen, .newWindow, .newTab].contains(s.action) {
                guard let a = await open(s.target) else { return "No app called \(s.target)" }   // it has to be open and in front to be seen there
                app = a
            } else if !s.target.isEmpty {
                let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                guard let i = Commands.pick(s.target, from: running.map(names)) else { return "\(s.target) isn't open" }
                app = running[i]
            }
            guard let word = await perform(s.action, app) else { return "\(app.map(name) ?? "That") wouldn't do it" }
            done.append(word)
        }
        return done.joined(separator: ", ")
    }

    /// Opens Instagram's Reels and moves on to the next one every few seconds, or at a thumb down, until an open palm closes into a fist, or a touch of the mouse or keyboard.
    private func reels() async -> (ok: Bool, String) {
        let page = "instagram.com/reel"
        func place(_ a: NSRunningApplication) async -> String { await withCheckedContinuation { c in screen.queue.async { [screen] in c.resume(returning: screen.list(a.processIdentifier).place) } } }
        func pause(_ secs: Double) async { let end = Date().addingTimeInterval(secs); while !stopped, Date() < end { try? await Task.sleep(for: .milliseconds(100)) } }
        tell("Opening Reels…")
        var app = NSWorkspace.shared.frontmostApplication
        if let a = app, await place(a).contains(page) {} else {
            app = try? await NSWorkspace.shared.open(URL(string: "https://www.instagram.com/reels/")!, configuration: NSWorkspace.OpenConfiguration())
        }
        guard let app else { return (false, "Couldn't open Instagram") }
        var now = ""
        for _ in 0..<20 where !stopped && !now.contains(page) { await pause(0.5); now = await place(app) }
        if !stopped, !now.contains(page) { return (false, "Instagram didn't show Reels. Are you logged in?") }
        // shortcut: the same time for each reel, as a web page does not say how long its video is; and it ends by itself after about 20 minutes, in case nobody is there
        var seen = 1, skipped = false, loud = false
        sign = nil; reeling = true; defer { reeling = false }
        while seen <= 200 {
            tell((skipped ? "Skipped. " : "") + "Reel \(seen)")
            if !loud { loud = await unmute(app) }   // once is enough: Instagram keeps it on for the next ones
            var end = Date().addingTimeInterval(6)
            while !stopped, sign != .skip, pending || Date() < end {
                if sign == .like { sign = nil; await like(app); end = max(end, Date().addingTimeInterval(2)) }
                try? await Task.sleep(for: .milliseconds(50))
            }
            skipped = sign == .skip
            guard !stopped, NSWorkspace.shared.frontmostApplication == app else { break }
            if ProcessInfo.processInfo.environment["MEKA_TRACE"] != nil { print("   ", await place(app), "sound", loud) }
            sign = nil; actions.press(kVK_DownArrow, []); seen += 1
        }
        return (true, "Scrolled \(seen) reel\(seen == 1 ? "" : "s")")
    }

    private func things(_ app: NSRunningApplication) async -> [Item] { await withCheckedContinuation { c in screen.queue.async { [screen] in c.resume(returning: screen.list(app.processIdentifier).items) } } }
    /// Turns on the sound, which Instagram starts without. False if it is still off.
    private func unmute(_ app: NSRunningApplication) async -> Bool {
        for _ in 0..<6 where !stopped {
            let items = await things(app)
            if let s = Commands.speaker(items) {
                if s.on { return true }
                guard !stopped, NSWorkspace.shared.frontmostApplication == app else { return false }
                let r = items[s.at].rect, p = CGPoint(x: r.midX, y: r.midY)
                // The volume slider opens under the pointer first. A click before that lands on the video and pauses it.
                actions.move(p); try? await Task.sleep(for: .milliseconds(500))
                guard !stopped, NSWorkspace.shared.frontmostApplication == app else { return false }
                flash(p); actions.click(p); try? await Task.sleep(for: .milliseconds(600))
                return Commands.speaker(await things(app))?.on == true
            }
            try? await Task.sleep(for: .milliseconds(300))   // the page is still coming
        }
        return false
    }
    /// Clicks the heart of the reel on show. Never takes a like back.
    private func like(_ app: NSRunningApplication) async {
        func heart() async -> (on: Bool, at: CGPoint)? {
            let items = await things(app)
            return Commands.heart(items).map { ($0.liked, CGPoint(x: items[$0.at].rect.midX, y: items[$0.at].rect.midY)) }
        }
        guard let h = await heart() else { tell("Can't find the like button"); return }
        if h.on { tell("Already liked"); return }
        guard !stopped, NSWorkspace.shared.frontmostApplication == app else { return }
        flash(h.at); actions.click(h.at); try? await Task.sleep(for: .milliseconds(500))
        tell(await heart()?.on == true ? "Liked it ❤️" : "Clicked like, but Instagram didn't take it")
    }

    // MARK: tasks inside an app

    /// Looks, makes one move, and looks again, until the model says it is done.
    private func work(_ goal: String) async -> (ok: Bool, String) {
        working = true
        defer { working = false }
        guard let big else { return (false, "The voice model didn't answer") }
        var past: [String] = [], typed = "", box: Item?, wrong = 0, last: (move: Agent.Move, items: [Item], times: Int)?
        tell("Looking at the page…")
        for _ in 0..<20 {
            guard let app = NSWorkspace.shared.frontmostApplication else { return (false, "Nothing is open") }
            let (place, items) = await look(app, after: last?.items.map(\.label))
            if stopped { return (false, "Stopped") }
            guard !items.isEmpty else { return (false, "Can't see anything to click in \(name(app))") }
            guard let answer = try? await big.ask(Agent.prompt(goal: goal, place: place, past: past, items: items), as: "screen").answer else { return (false, "The voice model didn't answer") }
            if ProcessInfo.processInfo.environment["MEKA_TRACE"] != nil { print("   \(Date().formatted(.iso8601.time(includingFractionalSeconds: true)).suffix(9)) \(items.count) things |", answer.replacingOccurrences(of: "\n", with: " | ")) }
            guard let move = Agent.read(answer, items: items, goal: goal), move == .wait || last.map({ $0.move != move || $0.items != items || $0.times < 2 }) ?? true else {
                wrong += 1; past.append("tried \(answer.split(whereSeparator: \.isNewline).last ?? "") but that did nothing")
                if wrong > 2 { return (false, "Got lost. It got as far as “\(place.prefix(40))”") }
                continue
            }
            last = (move, items, last.map { $0.move == move && $0.items == items ? $0.times + 1 : 1 } ?? 1)
            // Things can change while the model thinks: never act on another app, or after being told to stop.
            func ready() -> Bool { !stopped && NSWorkspace.shared.frontmostApplication == app }
            func middle(_ i: Item) -> CGPoint { CGPoint(x: i.rect.midX, y: i.rect.midY) }
            switch move {
            case .done: return (true, "Done")
            case .stuck(let why): return (false, "Couldn't finish: \(why.isEmpty ? "didn't find it" : why)")
            case .click(let i):
                let item = items[i], short = String(item.label.prefix(40))
                if Agent.asks(item.label) {
                    guard await allow("Press “\(short)” in \(name(app))" + (typed.isEmpty ? "" : ", with “\(typed)”")) else { return (false, "Stopped before “\(short)”") }
                }
                guard ready() else { return (false, "Stopped") }
                tell("Clicking “\(short)”"); actions.click(middle(item)); box = item.isText ? item : nil; past.append("clicked \(short)")
            case .type(let i, let words):
                guard ready() else { return (false, "Stopped") }
                tell("Typing “\(words.prefix(40))”"); actions.click(middle(items[i])); try? await Task.sleep(for: .milliseconds(300))
                guard ready() else { return (false, "Stopped") }
                actions.write(words); typed = words; box = items[i]; past.append("typed \(words) into \(items[i].label.prefix(30))"); try? await Task.sleep(for: .milliseconds(800))   // results take a moment
            case .enter:
                if !Agent.searches(box) { guard await allow("Press Return in “\(box?.label.prefix(40) ?? "this box")”" + (typed.isEmpty ? "" : ", with “\(typed)”")) else { return (false, "Stopped before pressing Return") } }
                guard ready() else { return (false, "Stopped") }
                actions.press(kVK_Return, []); past.append("pressed Return")
            case .scroll(let down, let i):
                guard ready() else { return (false, "Stopped") }
                actions.move(i.map { middle(items[$0]) } ?? CGPoint(x: NSScreen.screens[0].frame.midX, y: NSScreen.screens[0].frame.midY))
                actions.scroll(0, down ? -500 : 500); past.append("scrolled \(down ? "down" : "up")")
            case .back: guard ready() else { return (false, "Stopped") }; actions.press(kVK_ANSI_LeftBracket, .maskCommand); past.append("went back")
            case .wait: past.append("waited"); try? await Task.sleep(for: .seconds(1))
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
        return (false, "Gave up after 20 moves")
    }
    /// What is on screen once it has stopped changing, or after 8 seconds anyway. If it still looks like it did before the last move, that gets a moment to show.
    private func look(_ app: NSRunningApplication, after old: [String]?) async -> (place: String, items: [Item]) {
        let pid = app.processIdentifier, start = Date(), end = start.addingTimeInterval(8)
        var before: [String]?
        while true {
            let now = await withCheckedContinuation { c in screen.queue.async { [screen] in c.resume(returning: screen.list(pid)) } }
            let labels = now.items.map(\.label)
            if stopped || Date() > end || labels.count > 2 && labels == before && (labels != old || Date().timeIntervalSince(start) > 1.5) { return now }
            before = labels; try? await Task.sleep(for: .milliseconds(300))
        }
    }

    private func names(_ a: NSRunningApplication) -> [String] { [a.bundleURL?.deletingPathExtension().lastPathComponent, a.localizedName].compactMap { $0 } }
    private func name(_ a: NSRunningApplication) -> String { a.localizedName ?? "App" }

    private func title(_ app: URL) -> String { app.deletingPathExtension().lastPathComponent }
    /// Also one folder down, where some makers put theirs.
    private func installed() -> [URL] {
        func inside(_ f: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] }
        let top = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"].flatMap { inside(URL(fileURLWithPath: $0)) }
        let all = top + top.filter { $0.pathExtension.isEmpty }.flatMap(inside) + [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        return all.filter { $0.pathExtension == "app" && !title($0).lowercased().contains("uninstall") }
    }
    private func open(_ name: String) async -> NSRunningApplication? {
        let apps = installed()
        guard let i = Commands.pick(name, from: apps.map { [title($0)] }) else { return nil }
        return try? await NSWorkspace.shared.openApplication(at: apps[i], configuration: NSWorkspace.OpenConfiguration())
    }

    /// What was done, or nil if it could not be.
    private func perform(_ a: Action, _ app: NSRunningApplication?) async -> String? {
        switch a {
        case .volumeUp: media(0); media(0); return "Louder"
        case .volumeDown: media(1); media(1); return "Quieter"
        case .mute: media(7); return "Mute"
        case .playPause: media(16); return "Play / pause"
        case .nextTrack: media(17); return "Next"
        case .previousTrack: media(18); return "Previous"
        default: break
        }
        guard let app else { return nil }
        switch a {
        case .quit: return app.terminate() ? "Quit \(name(app))" : nil   // asks about unsaved work, never forces
        case .hide: app.hide(); return await wait({ app.isHidden }) ? "Hid \(name(app))" : nil   // macOS answers false even when it worked
        case .newWindow, .newTab, .closeTab:
            app.activate()
            guard await wait({ NSWorkspace.shared.frontmostApplication == app }) else { return nil }   // or the keys land in another app
            actions.press(a == .newWindow ? kVK_ANSI_N : a == .newTab ? kVK_ANSI_T : kVK_ANSI_W, .maskCommand)
            return a == .newWindow ? "New window" : a == .newTab ? "New tab" : "Closed the tab"
        default: break
        }
        // An app that was just opened needs a moment to show its window.
        var found: AXUIElement?
        let e = AXUIElementCreateApplication(app.processIdentifier)
        guard await wait({ found = self.element(e, "AXFocusedWindow") ?? self.element(e, "AXMainWindow"); return found != nil }), let w = found else { return nil }
        func set(_ k: String, _ v: CFTypeRef) -> Bool { AXUIElementSetAttributeValue(w, k as CFString, v) == .success }
        switch a {
        case .minimize: return set("AXMinimized", kCFBooleanTrue) ? "Minimized \(name(app))" : nil
        case .close:
            guard let b = element(w, "AXCloseButton"), AXUIElementPerformAction(b, "AXPress" as CFString) == .success else { return nil }
            return "Closed the window"
        case .fullScreen:
            var v: CFTypeRef?; AXUIElementCopyAttributeValue(w, "AXFullScreen" as CFString, &v)
            return set("AXFullScreen", v as? Bool == true ? kCFBooleanFalse : kCFBooleanTrue) ? "Full screen" : nil
        case .maximize, .leftHalf, .rightHalf:
            // shortcut: always the main display, like the overlay; pick the window's own screen when a second one is used
            let s = NSScreen.screens[0], f = s.visibleFrame, half = a != .maximize
            var p = CGPoint(x: a == .rightHalf ? f.midX : f.minX, y: s.frame.height - f.maxY), z = CGSize(width: half ? f.width / 2 : f.width, height: f.height)
            guard let at = AXValueCreate(.cgPoint, &p), let size = AXValueCreate(.cgSize, &z) else { return nil }
            _ = set("AXSize", size); let ok = set("AXPosition", at); _ = set("AXSize", size)   // twice: the old spot can limit the size
            return ok ? (half ? a == .leftHalf ? "On the left" : "On the right" : "Maximized") : nil
        default: return nil
        }
    }

    private func element(_ e: AXUIElement, _ k: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private func wait(_ ready: () -> Bool) async -> Bool {
        for _ in 0..<100 { if ready() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }
    /// The keys with speaker and play symbols, which work whatever is in front.
    private func media(_ key: Int) {
        for down in [true, false] {
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil,
                               subtype: 8, data1: key << 16 | (down ? 0xA : 0xB) << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
