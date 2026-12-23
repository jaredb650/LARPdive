import AppKit
import Carbon.HIToolbox
import MekaCore
import Vision

final class App: NSObject, NSApplicationDelegate {
    lazy var commander = Commander(actions, screen)
    let desktops = Desktops()
    let engine = Engine(), camera = Camera(), screen = ScreenReader(), actions = Actions(), recorder = Recorder()
    var clock = 0.0, overlay: Overlay!, item: NSStatusItem!, on = false, chooser = HandChooser(), both = BothHands(), stylus = Stylus(), inkUntil = 0.0, overview = false, picker = Picker()
    var targets: [Target] = [], reticle: CGPoint?, lastPress = CGPoint.zero, pressedAt = 0.0, pressedBy = CGPoint.zero, scanning = false, scannedAt = 0.0, pausedUntil = 0.0, message: (String, until: Double, warning: Bool)?
    var asked: (rect: CGRect, t: Double)?, talking = false, commandFrom: Date?, plan: (what: Commander.Plan, until: Double, then: (Bool?) -> Void)?, working = false, thumb = Thumb(), signs = ReelSigns(), nope = Nope(), scrollAxis = CGPoint.zero, hotKey: EventHotKeyRef?, larpKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ n: Notification) {
        overlay = Overlay(); overlay.place = { [unowned self] in spot($0) }; overlay.larp.micLive = { [unowned self] in talking || actions.recording }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        camera.onFrame = { [unowned self] in frame($0, $1) }
        let mask: NSEvent.EventTypeMask = [.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel]
        NSEvent.addGlobalMonitorForEvents(matching: mask) { [unowned self] e in
            guard e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Actions.tag else { return }
            pausedUntil = CACurrentMediaTime() + 1.5; actions.stopGlide()
            if working { Task { @MainActor in commander.stopped = true } }   // hands on the Mac means the user takes over
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] n in
            guard on, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() else { return }
            screen.queue.async { self.screen.wake(a.processIdentifier) }
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, e, me in
            let app = Unmanaged<App>.fromOpaque(me!).takeUnretainedValue(); var key = EventHotKeyID()
            GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            if key.id == 2 { app.larp() } else { app.toggle() }
            return noErr
        }, 1, [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))], Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D454B41, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D454B41, id: 2), GetApplicationEventTarget(), 0, &larpKey)
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in if on { screen.queue.async { self.screen.rouseFront() } } }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        actions.askToRead()
        toggle()
    }
    func applicationWillTerminate(_ n: Notification) { recorder.stop(); screen.queue.sync { screen.restore() } }

    @objc func toggle() {
        on.toggle(); both = BothHands(); overlay.show(on); menu()
        Task { @MainActor in if on { commander.prepare() } else { commander.stop() } }   // off gives the memory back
        if on {
            recorder.start(); overlay.status("Starting the camera…")
            screen.queue.async { self.screen.wakeVisible() }
            camera.start { [unowned self] problem in if let problem { overlay.status(problem) } }
        } else {
            camera.stop(); recorder.stop(); letGo(); actions.stopGlide(); overlay.talkBox(nil); talking = false; overlay.askDone()
            let asked = plan; plan = nil; asked?.then(nil)
            Task { @MainActor in commander.stopped = true }
            screen.queue.async { self.screen.restore() }
        }
    }
    @objc func larp() { larp(!overlay.larping) }
    func larp(_ want: Bool) {
        if want, !on { toggle() }
        overlay.larping = want; menu(); say(want ? "LARP mode engaged" : "LARP mode off", 2)
    }
    func menu() {
        item.button?.image = NSImage(systemSymbolName: on ? "hand.raised.fill" : "hand.raised", accessibilityDescription: "LARPdive")
        let m = NSMenu()
        for (title, sel, key) in [(on ? "Turn off" : "Turn on", #selector(toggle), "m"), (overlay.larping ? "Disengage LARP mode" : "Engage LARP mode", #selector(larp as () -> Void), "l"), ("Show hand recordings", #selector(recordings), ""), ("Quit LARPdive", #selector(quit), "q")] {
            m.addItem(withTitle: title, action: sel, keyEquivalent: key).target = self
        }
        m.items.prefix(2).forEach { $0.keyEquivalentModifierMask = [.control, .option] }
        item.menu = m
    }
    @objc func recordings() { NSWorkspace.shared.open(Recorder.folder) }
    @objc func quit() { NSApp.terminate(nil) }

    // MARK: each camera frame

    /// An eighth of the screen's area at a normal distance.
    var radius: Double { stylus.active ? (stylus.recording ? 11 : 5) : (overlay.size.width * overlay.size.height / 8 / .pi).squareRoot() * (reticle == nil ? engine.zoom : engine.grab.zoom) }
    var center: CGPoint { stylus.active ? spot(stylus.tip) : at(reticle == nil ? engine.aim : engine.grab.aim) }
    func at(_ a: P) -> CGPoint { CGPoint(x: a.x * overlay.size.width, y: a.y * overlay.size.height) }
    /// Where a fingertip in the camera picture is on the screen.
    func spot(_ tip: P) -> CGPoint { at(engine.tune.onScreen(tip: tip)) }
    func say(_ s: String, _ secs: Double = 1.2, warning: Bool = false) { message = (s, CACurrentMediaTime() + secs, warning) }

    func frame(_ t: Double, _ hands: [Hand]) {
        guard on else { return }
        clock = t
        let trusted = AXIsProcessTrusted(), now = CACurrentMediaTime(), paused = now < pausedUntil
        if plan != nil || working || paused || stylus.dragging { nope = Nope() }   // a thumb means something else there, or nothing
        if let plan { confirm(plan.what, until: plan.until, paused && !plan.what.simple ? [] : hands, t); overlay.hand(hands.first, all: hands); return }
        if working {   // the model is clicking; a hand can only stop it, or say what it thinks of a reel
            _ = engine.rest(t); overlay.track(nil, radius: 0, aim: nil); overlay.hand(hands.first, all: hands)
            let reeling = MainActor.assumeIsolated { commander.reeling }
            if reeling {
                let s = signs.feed(hands, t), pending = signs.pending
                MainActor.assumeIsolated { if s == .stop { commander.stopped = true } else if let s { commander.sign = s }; commander.pending = pending }
            } else if thumb.feed(hands, t) == false { Task { @MainActor in commander.stopped = true } }
            overlay.status((message?.0 ?? "Working…") + (reeling ? "\n👎 skip   👍 like   ✋→✊ stop" : "\n👎 to stop"), heading: "Doing it", accent: FocusHUD.mint); return
        }
        if let sign = nope.feed(hands, t), trusted { never(sign) }
        // A hand that is grabbing or about to finishes that first.
        let busy = engine.locked || engine.hold > 0 || engine.finishing
        let drawn = busy ? nil : stylus.feed(hands, t, hold: engine.awake ? Stylus.hold : engine.tune.palmHold)
        let two = Array(hands.prefix(2)), hand = stylus.active ? nil : chooser.choose(two)
        for h in hands { recorder.hand(h, followed: h.pts == hand?.pts) }
        for e in stylus.active ? engine.rest(t) : hand.map({ Thumb.read($0) == false ? engine.tick(t) : engine.feed($0) }) ?? engine.tick(t) {   // a thumb down is no fist, so it clicks nothing
            switch e { case .circle, .reticle, .scroll: break; default: recorder.note(t, "\(e)") }
            if trusted, !paused { act(e) } else if e == .sleep || e == .cancel || e == .drop { act(e) }
        }
        if let drawn {
            if case .drag = drawn {} else { recorder.note(t, "drew \(drawn)") }
            if trusted, !paused { type(drawn) }
        }
        let available = trusted && !paused && !stylus.usingHands && !busy && !engine.locked && reticle == nil
        if both.feed(hands, t, overview: overview, enabled: available, awake: engine.awake) {
            setOverview(!overview, at: t)
        }
        if paused { letGo() }
        let show = engine.awake && !paused && (engine.shape == .palm || stylus.active || engine.hold > 0 || reticle != nil)
        if show, !stylus.busy, trusted, !scanning, now - scannedAt > (reticle == nil || overview ? 0.25 : 0.6) { scan() }
        // Windows are big, so with all of them on show the one under the open hand lights up already. So does what a finger points at.
        if reticle == nil { if show, stylus.active, !stylus.busy { picker.exact(targets, at: center) } else if show, overview, !stylus.active { picker.update(targets, at: center) } else { picker.clear() } }
        overlay.track(show ? center : nil, radius: radius, aim: reticle, dot: stylus.active,
                      recording: stylus.recording, hold: engine.hold,
                      near: stylus.active || reticle == nil && !(overview && show) ? [] : targets,
                      pick: picker.pick)
        if now > inkUntil {
            overlay.ink(show && stylus.recording ? stylus.line.map(spot) : [], .systemRed.withAlphaComponent(0.8))
        }
        overlay.hand(hand ?? hands.first, all: hands)
        // With two hands up, say how each is read, left to right as on screen.
        let read = hands.compactMap(Features.init).sorted { $0.center.x < $1.center.x }.map(\.sign)
        let signs = read.count > 1 ? "   " + read.joined(separator: " ") : ""
        if !trusted {
            overlay.status("Allow LARPdive in Settings › Privacy & Security › Accessibility", heading: "Access needed")
        } else if let message, now < message.until {
            overlay.status(message.0, heading: "LARPdive" + signs, accent: message.warning ? FocusHUD.warning : FocusHUD.amber)
        } else if paused || !engine.awake {
            overlay.status(paused ? "Using the mouse or keyboard" : "Raise an open hand to begin",
                           heading: paused ? "Paused" : "Asleep", accent: .lightGray)
        } else if talking {
            overlay.status("🤙 to finish\n👎 to throw it away", heading: commandFrom == nil ? "Listening" : "Say a command", accent: FocusHUD.mint)
        } else {
            let (mode, hint) = label
            let accent = stylus.recording || picker.pick?.risky == true ? FocusHUD.warning :
                reticle != nil || stylus.active ? FocusHUD.mint : FocusHUD.amber
            overlay.status(hint, heading: mode + signs, accent: accent)
        }
    }
    var label: (String, String) {
        if stylus.dragging { return ("Desktops", "Drag left or right to switch") }
        if stylus.recording { return ("Drawing", "Open your hand to finish") }
        if stylus.active { return ("Pointer", "Pinch to click, fist to draw\n← Enter  → Del  ↑ Undo  ↓ Cmd") }
        if engine.hold > 0 { return reticle == nil ? ("Locking", "Keep your fist closed") : ("Clicking", "Keep your fist closed") }
        if reticle != nil { return engine.aiming ? ("Aim", "Pinch or make a fist to click") : ("Locked", "Open your hand to aim") }
        if both.ready { return ("Two palms", overview ? "Bring palms together to return" : "Spread apart to see all windows") }
        return switch engine.shape {
        case .palm: overview ? ("Windows", "Grab a window to bring it forward") : ("Position", "Make a fist to lock the zone")
        case .point: ("Pointer", "Raise your other palm to draw")
        case .fist: ("Ready", "Open your hand first")
        case .pinch: ("Scrolling", "Release the pinch to stop")
        case .phone: ("Voice", "Hold the phone gesture")
        case .none: ("Ready", "Show an open hand to move")
        }
    }
    func setOverview(_ open: Bool, at t: Double) {
        screen.queue.async { [self] in
            guard let visible = screen.overviewVisible() else { return }
            DispatchQueue.main.async { [self] in
                let now = CACurrentMediaTime()
                guard on, now >= pausedUntil, !stylus.usingHands, !engine.locked, engine.awake,
                      clock - t < 0.5, visible != open else { return }
                actions.toggleOverview()
                recorder.note(t, open ? "overview" : "overview closed")
                overview = open; scannedAt = now; targets = []; picker.clear()
                say(open ? "Grab a window or bring palms together to return" : "Back to your window", 1)
            }
        }
    }

    func scan() {
        scanning = true; scannedAt = CACurrentMediaTime()
        let c = center, r = stylus.active ? Picker.reach * 2 : radius, started = scannedAt
        screen.queue.async { [self] in
            let (found, isOverview) = screen.targets(around: c, radius: r)
            DispatchQueue.main.async { [self] in
                scanning = false
                guard started == scannedAt else { return }
                if overview, !isOverview, reticle == nil { picker.clear() }
                overview = isOverview
                // Only what the circle touches.
                targets = found.filter { hypot(max(0, abs($0.rect.midX - c.x) - $0.rect.width / 2), max(0, abs($0.rect.midY - c.y) - $0.rect.height / 2)) < r }
                if let p = reticle { picker.update(targets, at: p) }
            }
        }
    }
    func letGo() { reticle = nil; picker.clear(); desktops.drop(0) }

    func type(_ r: Stylus.Result) {
        if case .drag(let far) = r { desktops.drag(far); return }
        if case .drop(let speed) = r { desktops.drop(speed); return }
        if case .click(let tip) = r {
            let p = spot(tip), now = CACurrentMediaTime()
            // A second pinch right away is a double-click, unless the first one is waiting to be confirmed.
            if asked == nil, now - pressedAt < 0.8, hypot(p.x - pressedBy.x, p.y - pressedBy.y) < Picker.reach { overlay.flash(at: lastPress); actions.click(lastPress, again: true); pressedAt = 0; say("Double-click"); return }
            pressedBy = p; picker.exact(targets, at: p); press(p, exact: true); return
        }
        var color = NSColor.systemGray
        if r == .swipe(.down) { command(); color = .systemGreen }
        else if case .swipe(let way) = r, let s = Actions.swipes[way] { actions.press(s.key, s.flags); say(s.name); color = .systemGreen } else { say("Didn't catch that. Nothing typed", 1.5) }
        overlay.ink(stylus.line.map(spot), color); inkUntil = CACurrentMediaTime() + 0.4
    }

    /// Clicks what is highlighted, or this very spot if nothing is.
    func press(_ r: CGPoint, exact: Bool = false) {
        let t = picker.pick, p = exact ? r : t.map { Picker.clickPoint($0.rect, r) } ?? r, now = CACurrentMediaTime()
        recorder.note(0, "clicked targets=\(targets.count) snapped=\(t != nil) overview=\(overview)")
        letGo()
        if let t, t.risky, !(asked.map { now - $0.t < 8 && hypot($0.rect.midX - t.rect.midX, $0.rect.midY - t.rect.midY) < 8 } ?? false) {
            overlay.flash(at: p, confirmation: t.rect)
            asked = (t.rect, now); say("Repeat on the red target to confirm", 3, warning: true); return
        }
        overlay.flash(at: p)
        asked = nil; lastPress = p; pressedAt = now; actions.click(p)
    }

    func act(_ e: HandEvent) {
        switch e {
        case .wake: say("Awake", 0.6)
        case .sleep, .cancel: letGo()
        case .drop: letGo(); chooser.release(); say("Left the zone. Cancelled.", 1.5)
        case .circle: break
        case .lock:
            actions.stopGlide()
            // Windows are big enough to take with one fist.
            if overview { picker.update(targets, at: center); if picker.pick != nil { _ = engine.rest(clock); press(center); chooser.release(); return } }
            reticle = center; scannedAt = 0
        case .reticle(let f):
            guard reticle != nil else { return }
            let p = CGPoint(x: min(overlay.size.width - 1, max(0, center.x + f.x * radius)), y: min(overlay.size.height - 1, max(0, center.y + f.y * radius)))
            reticle = p; picker.update(targets, at: p)
        case .click:
            if let r = reticle { press(r) }
            if !engine.finishing { chooser.release() }
        case .doubleClick:
            if asked == nil { overlay.flash(at: lastPress); actions.click(lastPress, again: true); say("Double-click") }
        case .scrollStart: actions.stopGlide(); scrollAxis = .zero; actions.move(center)
        case .scroll(let d):
            // Settle on one direction so a page does not wobble sideways.
            let x = d.x * 2600, y = d.y * 2600
            scrollAxis.x = scrollAxis.x * 0.9 + abs(x); scrollAxis.y = scrollAxis.y * 0.9 + abs(y)
            actions.scroll(scrollAxis.x < scrollAxis.y / 2 ? 0 : x, scrollAxis.y < scrollAxis.x / 2 ? 0 : y)
        case .scrollEnd(let v): actions.throwPage(v.x * 2600, v.y * 2600)
        case .phone: letGo(); talk()
        }
    }

    /// Thumb down: Escape, or if something is being said, throw that away. A second one right after empties the text box.
    func never(_ sign: Nope.Sign) {
        letGo(); stylus = Stylus(); _ = engine.rest(clock); chooser.release(); actions.stopGlide()
        recorder.note(clock, "thumb down \(sign)")
        if actions.recording {
            let command = commandFrom != nil; commandFrom = nil
            Task { @MainActor in say(await actions.discard() ? "Thrown away" : "Superwhisper kept recording", 2); if command { _ = await actions.useCommandMode(false) } }
            return
        }
        screen.queue.async { [self] in
            if sign == .once { screen.keepBox() }   // before Escape, which can take the cursor out of it
            let ready = sign == .twice && screen.backToBox()
            DispatchQueue.main.async { [self] in
                guard sign == .twice else { actions.press(kVK_Escape, []); say("⎋ Escape"); return }
                guard ready else { say("No text box to clear", 2); return }
                actions.press(kVK_ANSI_A, .maskCommand); actions.press(kVK_Delete, []); say("Cleared the box. Swipe ↑ to undo", 2.5)
            }
        }
    }

    // MARK: talking

    func talk() {
        if actions.recording { actions.record(false); say("Finished. Your words are on the way", 2); return }
        guard actions.whisperRunning else { say("Superwhisper isn't open", 2); return }
        say("Finding the box…")
        screen.queue.async { [self] in
            let box = screen.guessBox()
            DispatchQueue.main.async { [self] in
                switch box {
                case .none: say("No text box found. Click one first, then 🤙", 3); return
                case .click(let r): actions.click(Picker.clickPoint(r, CGPoint(x: r.midX, y: r.midY))); overlay.talkBox(r)
                case .ready(let r): overlay.talkBox(r)
                }
                overlay.larp.hush(); actions.record(true); message = nil; talking = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.watchTalking() }
            }
        }
    }
    func watchTalking() {
        guard on, actions.recording else {
            talking = false; overlay.talkBox(nil)
            if let from = commandFrom { commandFrom = nil; obey(from) }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (commandFrom == nil ? 0.3 : 0.05)) { self.watchTalking() }
    }

    /// Like talking, but the words are done instead of typed.
    func command() {
        if actions.recording { actions.record(false); return }
        guard actions.whisperRunning else { say("Superwhisper isn't open", 2); return }
        guard commandFrom == nil else { return }
        commandFrom = Date()
        Task { @MainActor in
            guard await actions.useCommandMode(true) else {
                commandFrom = nil; _ = await actions.useCommandMode(false)
                say("Superwhisper has no “Meka Commands” mode", 3); return
            }
            overlay.larp.hush(); actions.record(true); message = nil; talking = true
            try? await Task.sleep(for: .seconds(1)); watchTalking()
        }
    }
    func obey(_ from: Date) {
        say("Thinking…", 5)
        Task { @MainActor in
            let said = on ? await actions.heard(since: from) : nil
            _ = await actions.useCommandMode(false)
            guard on else { return }
            guard let said else { say("Didn't hear anything", 2); return }
            if let want = Commands.larp(said, on: overlay.larping) { larp(want); return }
            let reply = await commander.understand(said)
            guard on else { return }
            switch reply {
            case .say(let s): say(s, 3)
            case .ask(let p):
                ask(p) { [self] answer in
                    if answer == true { begin(p) } else { say(answer == nil ? "No answer, so nothing was done" : "Cancelled. Nothing was done", 2.5) }
                }
            }
        }
    }
    func begin(_ p: Commander.Plan) {
        say("On it…", 5); thumb = Thumb(); signs = ReelSigns(); working = p.steps.contains { [.task, .reels].contains($0.action) }
        Task { @MainActor in
            commander.flash = { [weak self] in self?.overlay.flash(at: $0) }
            commander.larp = { [weak self] in self?.larp($0) }
            commander.tell = { [weak self] in self?.say($0, 10) }
            commander.allow = { [weak self] what in
                await withCheckedContinuation { c in
                    guard let self, self.on else { c.resume(returning: false); return }
                    self.ask(Commander.Plan(said: p.said, steps: [], lines: [what], front: nil)) { yes in self.thumb = Thumb(); c.resume(returning: yes == true) }
                }
            }
            let result = await commander.run(p); working = false; say(result, 3)
        }
    }
    func ask(_ p: Commander.Plan, then: @escaping (Bool?) -> Void) {
        letGo(); stylus = Stylus(); thumb = Thumb(); message = nil; plan = (p, CACurrentMediaTime() + (p.simple ? Commander.wait : 20), then)
    }
    /// Shows what was understood until a thumb says yes or no. A simple command goes ahead by itself after a moment. No other gesture counts meanwhile, so a fist on its way to a thumb clicks nothing.
    func confirm(_ p: Commander.Plan, until: Double, _ hands: [Hand], _ t: Double) {
        for h in hands { recorder.hand(h, followed: false) }
        _ = engine.rest(t)
        var answer = thumb.feed(hands, t)
        let now = CACurrentMediaTime(), stopping = p.simple && thumb.up == false
        if stopping { plan?.until = until + max(0, 0.3 - (until - now)) }   // a thumb down that has begun is never too late
        if answer == nil, p.simple, !stopping, now > until { answer = true }
        guard answer != nil || now > until && !stopping else {
            overlay.track(nil, radius: 0, aim: nil); overlay.ink([], .clear)
            overlay.status(p.simple ? "Thumb down to cancel" : "Thumb up to do it,\nthumb down to cancel", heading: p.simple ? "About to do this" : "Is this right?", accent: FocusHUD.mint)
            overlay.ask(p.said, p.lines, up: thumb.up, hold: thumb.hold, loading: p.simple ? 1 - max(0, until - now) / Commander.wait : nil); return
        }
        recorder.note(t, "answered \(answer.map { $0 ? "yes" : "no" } ?? "nothing")")
        let then = plan?.then; plan = nil; overlay.askDone(); then?(answer)
    }
}

// Developer checks: --plan <sentence>... | --hear <sound file> | --do <sentence> | --image <photo>... | --replay <recording> | --scan <x> <y> | --box | --mic | --look <photo> <out.png>
let args = CommandLine.arguments
func picture(_ path: String) -> CGImage? { NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
func hands(_ img: CGImage) -> [Hand] { Reader().read(VNImageRequestHandler(cgImage: img), aspect: Double(img.width) / Double(img.height), t: 0) }
switch args.dropFirst().first {
case "--image":
    for path in args.dropFirst(2) {
        guard let img = picture(path), let h = hands(img).first, let f = Features(h) else { print((path as NSString).lastPathComponent, "no hand"); continue }
        let e = Engine(); for i in 0..<10 { _ = e.feed(Hand(t: Double(i) / 30, pts: h.pts, conf: h.conf)) }
        print((path as NSString).lastPathComponent, "=>", e.shape.rawValue, String(format: "openness %.2f pinch %.2f thumb %.2f", f.openness, f.pinch, f.thumbOut), Thumb.read(h).map { $0 ? "THUMB UP" : "THUMB DOWN" } ?? "")
    }
case "--stylus":   // pairs of photos, finger + palm then finger + fist: does each pair start recording, and stop again?
    for i in stride(from: 2, to: args.count - 1, by: 2) {
        var d = Stylus(), line = "", good = true
        for (n, path) in [args[i], args[i + 1], args[i]].enumerated() {
            let hs = hands(picture(path)!); var done = 0
            for k in 0..<15 { let t = Double(n * 15 + k) / 30; if d.feed(hs.map { Hand(t: t, pts: $0.pts, conf: $0.conf) }, t) != nil { done += 1 } }
            good = good && d.active && d.recording == (n == 1) && done == (n == 2 ? 1 : 0)
            line += (d.active ? "on " : "OFF ") + (d.recording ? "rec " : "") + hs.compactMap(Features.init).map(\.sign).joined() + "  "
        }
        print(good ? "good" : "BAD", line, args[i], args[i + 1])
    }
case "--replay":
    let e = Engine(), all = try Recorder.read(args[2])
    var last = Shape.none, chooser = HandChooser(), stylus = Stylus(), was = false, both = BothHands(), overview = false
    func at(_ t: Double) -> String { String(format: "%.2f", t - all[0][0].t) }
    for raw in all {
        let t = raw[0].t
        let busy = e.locked || e.hold > 0 || e.finishing
        if !busy, let r = stylus.feed(raw, t, hold: e.awake ? Stylus.hold : e.tune.palmHold) { if case .drag = r {} else { print(at(t), "drew", r) } }
        if stylus.active != was { was = stylus.active; print(at(t), was ? "gesture mode" : "gesture mode off") }
        for ev in stylus.active ? e.rest(t) : chooser.choose(Array(raw.prefix(2))).map(e.feed) ?? e.tick(t) {
            switch ev { case .circle, .reticle, .scroll: break; default: print(at(t), ev) }
        }
        if both.feed(raw, t, overview: overview, enabled: !busy && !e.locked && !stylus.usingHands, awake: e.awake) {
            overview.toggle()
            print(at(t), overview ? "overview" : "overview closed")
        }
        if e.shape != last { last = e.shape; print(at(t), "shape", last.rawValue) }
    }
case "--scan":
    let s = ScreenReader(), c = CGPoint(x: Double(args[2])!, y: Double(args[3])!)
    _ = s.targets(around: c, radius: 277); usleep(700_000)   // the first look only wakes Chrome-based apps
    let start = Date(), t = s.targets(around: c, radius: 277).found
    print("trusted", AXIsProcessTrusted(), "targets", t.count, "text", t.filter(\.isText).count, "red", t.filter(\.risky).count, "ms", Int(-start.timeIntervalSinceNow * 1000))
    t.prefix(6).forEach { print("  ", $0.rect) }
case "--tree":   // roles and sizes only, to see why an app shows nothing
    let app = AXUIElementCreateApplication(pid_t(args[2])!), s = ScreenReader()
    for name in args.count > 3 ? [args[3]] : [] { print(name, "->", AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue).rawValue); sleep(2) }
    var todo: [(AXUIElement, Int)] = [(app, 0)], n = 0, roles: [String: Int] = [:]
    while !todo.isEmpty, n < 3000 { let (e, d) = todo.removeFirst(); n += 1; guard let x = s.node(e) else { continue }; roles[x.role, default: 0] += 1
        if d < 5, n < 25 { print(String(repeating: " ", count: d), x.role, x.rect, "kids", x.kids.count) }; todo += x.kids.map { ($0, d + 1) } }
    print(n, roles.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key) \($0.value)" })
case "--nap":   // --nap pid step...: set a switch (on:Name, off:Name) or wait:secs, and report whenever the page comes or goes
    let s = ScreenReader(), app = AXUIElementCreateApplication(pid_t(args[2])!), t0 = Date()
    func page() -> String {
        var v: CFTypeRef?; AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &v)
        var todo = (v as? [AXUIElement]) ?? [], i = 0, web = "no page"
        while i < todo.count, i < 60 { if let n = s.node(todo[i]) { if n.role == "AXWebArea", web == "no page" { web = "page at \(i), kids \(min(1, n.kids.count))" }; todo += n.kids }; i += 1 }
        return web + (i < 60 ? " asleep" : " awake")
    }
    func watch(_ secs: Double) { let end = Date().addingTimeInterval(secs); var last = ""
        while Date() < end { let p = page(); if p != last { last = p; print(String(format: "%.1f", -t0.timeIntervalSinceNow), p) }; usleep(300_000) } }
    watch(0.5)
    for step in args.dropFirst(3) {
        let q = step.split(separator: ":").map(String.init)
        if q[0] == "use" {   // the real finder, over and over, as the app does it
            s.only = pid_t(args[2])!; s.wake(s.only!); var last = -1; let end = Date().addingTimeInterval(Double(q[1])!)
            while Date() < end { let n = s.targets(around: CGPoint(x: 220, y: 95), radius: 277).found.count; if n != last { last = n; print(String(format: "%.1f", -t0.timeIntervalSinceNow), n, "targets") }; usleep(250_000) }
            continue
        }
        if q[0] == "wait" { watch(Double(q[1])!) } else { print(String(format: "%.1f", -t0.timeIntervalSinceNow), step, AXUIElementSetAttributeValue(app, q[1] as CFString, q[0] == "on" ? kCFBooleanTrue : kCFBooleanFalse).rawValue) }
    }
case "--missing":   // what an app says can be pressed or typed in, against what the finder returns
    let s = ScreenReader(), pid = pid_t(args[2])!, app = AXUIElementCreateApplication(pid)
    s.only = pid; s.wake(pid); sleep(2)
    func get(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, n as CFString, &v); return v }
    guard let w = get(app, "AXFocusedWindow") ?? get(app, "AXMainWindow"), let area = s.node(w as! AXUIElement)?.rect else { print("no window"); exit(1) }
    var got: [Target] = []
    for x in stride(from: area.minX + 150, to: area.maxX, by: 250) { for y in stride(from: area.minY + 150, to: area.maxY, by: 250) { got += s.targets(around: CGPoint(x: x, y: y), radius: 277).found } }
    var todo: [(e: AXUIElement, up: [CGRect], pressed: Bool)] = [(w as! AXUIElement, [], false)], i = 0, shown = 0, count: [String: (Int, Int)] = [:]
    while i < todo.count, i < 9000 {
        let (e, up, _) = todo[i]; i += 1
        guard let n = s.node(e) else { continue }
        todo += n.kids.map { ($0, Array((up + [n.rect]).suffix(3)), false) }
        guard n.rect.width >= 4, n.rect.height >= 4, area.contains(CGPoint(x: n.rect.midX, y: n.rect.midY)) else { continue }
        var a: CFArray?; AXUIElementCopyActionNames(e, &a)
        let acts = a as? [String] ?? []; var set = DarwinBoolean(false); AXUIElementIsAttributeSettable(e, "AXValue" as CFString, &set)
        var foc = DarwinBoolean(false); AXUIElementIsAttributeSettable(e, "AXFocused" as CFString, &foc)
        let typed = set.boolValue && !["AXScrollBar", "AXSplitter", "AXSlider"].contains(n.role)
        guard acts.contains("AXPress") || typed else { continue }
        let hit = got.contains { abs($0.rect.midX - n.rect.midX) < 8 && abs($0.rect.midY - n.rect.midY) < 8 }
        let k = n.role + (typed ? " typed" : ""); count[k, default: (0, 0)].0 += 1; if hit { count[k]!.1 += 1 }
        if !hit, shown < 45 { shown += 1; print("MISS", n.role, n.subrole, n.enabled ? "" : "disabled", String(format: "%.0f,%.0f %.0fx%.0f", n.rect.minX, n.rect.minY, n.rect.width, n.rect.height), typed ? "typed" : "", foc.boolValue ? "focusable" : "", "|", n.label.prefix(24), "| parent", up.last.map { String(format: "%.0fx%.0f", $0.width, $0.height) } ?? "") }
    }
    print("nodes", i, "area", area); count.sorted { $0.key < $1.key }.forEach { print("  ", $0.key, "found", $0.value.1, "of", $0.value.0) }
case "--overview":   // opens Mission Control, lists what can be picked, closes it again
    let s = ScreenReader(), a = Actions()
    a.toggleOverview(); RunLoop.main.run(until: Date() + 1.3)
    let start = Date(), r = s.targets(around: CGPoint(x: 864, y: 560), radius: 277)
    print("open", r.overview, "targets", r.found.count, "biggest", r.found.map { $0.rect.width }.max() ?? 0, "ms", Int(-start.timeIntervalSinceNow * 1000))
    a.toggleOverview(); RunLoop.main.run(until: Date() + 1.2)
    print("after closing", s.targets(around: CGPoint(x: 864, y: 560), radius: 277).overview)
case "--plan":   // what the model makes of each sentence, without doing it
    let c = Commander(Actions()), all = Array(args.dropFirst(2))
    Task { @MainActor in
        _ = try? await c.plan("Hello")   // waits until both are loaded
        for said in all {
            let t = Date(), p = try? await c.plan(said)
            print(Int(-t.timeIntervalSinceNow * 1000), "ms", said, "=>", p.map { $0.isEmpty ? "refused" : $0.map { "\($0.action) \($0.target)" }.joined(separator: " | ") } ?? "no answer")
        }
        exit(0)
    }
    RunLoop.main.run()
case "--hear":   // a sound file through Superwhisper and the command mode, instead of the microphone; prints the plan only
    Task { @MainActor in
        let a = Actions(), c = Commander(a)
        guard !a.recording else { print("Superwhisper is recording"); exit(1) }   // a file would cut that off and leave the microphone stuck on
        let ready = await a.useCommandMode(true); c.prepare()
        guard ready else { print("no command mode"); exit(1) }
        let t = Date(), o = NSWorkspace.OpenConfiguration(); o.activates = false
        _ = try? await NSWorkspace.shared.open([URL(fileURLWithPath: args[2])], withApplicationAt: URL(fileURLWithPath: "/Applications/superwhisper.app"), configuration: o)
        let said = await a.heard(since: t), ms = Int(-t.timeIntervalSinceNow * 1000)
        print("back to dictation", await a.useCommandMode(false), "| heard after", ms, "ms:", said ?? "nothing")
        if let said { print((try? await c.plan(said)) ?? []) }
        exit(0)
    }
    RunLoop.main.run()
case "--do":   // does it for real
    Task { @MainActor in 
        let c = Commander(Actions())
        switch await c.understand(args[2]) { case .say(let s): print(s); case .ask(let p): print(p.lines); print(await c.run(p)) }
        try? await Task.sleep(for: .milliseconds(300)); exit(0) }   // keys need a moment to arrive
    RunLoop.main.run()
case "--list":   // what the model would see in an app
    let r = ScreenReader().list(pid_t(args[2])!); print(r.place); for (i, x) in r.items.enumerated() { print(i + 1, x.kind, x.label, NSStringFromRect(x.rect)) }
case "--box": print(ScreenReader().guessBox())
case "--mic": print("superwhisper open", Actions().whisperRunning, "recording", Actions().recording)
case "--look":   // draws the overlay with a made-up screen and saves a picture of it
    let app = NSApplication.shared; app.setActivationPolicy(.accessory)
    let o = Overlay(), row = (0..<4).map { Target(rect: CGRect(x: 600 + $0 * 90, y: 400, width: 70, height: 30)) }
    o.show(true); o.status("Pinch or make a fist to click", heading: "Aim", accent: FocusHUD.mint); let hs = hands(picture(args[2])!); o.hand(hs.first, all: hs)
    o.track(CGPoint(x: 760, y: 480), radius: 277, aim: CGPoint(x: 730, y: 425), near: row, pick: row[1])
    if args.count > 5 { o.ask(args[4], Array(args.dropFirst(5)), up: true, hold: 0.6, loading: args.count == 6 ? 0.6 : nil) }   // --look <photo> <out.png> <what was said> <step>...
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        typealias Grab = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let f = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Grab.self)
        if let c = f(.null, 8, UInt32(app.windows.first { $0.isVisible }!.windowNumber), 1)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[3])); print("saved", c.width, c.height)
        } else { print("no picture") }
        exit(0)
    }
    app.run()
case "--larp": try larpFilm(args[2])   // <folder>: LARP mode as a film with sound, without a screen or a speaker
case let flag? where flag.hasPrefix("--"): print("unknown option", flag); exit(2)
default:
    let app = NSApplication.shared, delegate = App()
    app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
}
