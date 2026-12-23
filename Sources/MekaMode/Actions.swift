import AppKit
import Carbon.HIToolbox
import CoreAudio
import MekaCore

/// Mouse events and Superwhisper. Events carry a tag so Meka Mode can tell its own from the user's.
final class Actions {
    static let tag: Int64 = 0x4D454B41
    private let source: CGEventSource? = { let s = CGEventSource(stateID: .hidSystemState); s?.userData = Actions.tag; return s }()
    private var rest = CGPoint.zero, glide: Timer?, lastClick: (t: Date, p: CGPoint, n: Int64)?

    private func mouse(_ type: CGEventType, _ p: CGPoint, _ n: Int64 = 1) {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: n)
        e?.post(tap: .cghidEventTap)
    }
    /// What each finger swipe types. Delete takes a whole word: a plain delete would throw away mail or files when no text box is in use.
    static let swipes: [Swipe: (name: String, key: Int, flags: CGEventFlags)] = [
        .left: ("⏎ Enter", kVK_Return, []), .right: ("⌫ Deleted a word", kVK_Delete, .maskAlternate), .up: ("↩︎ Undo", kVK_ANSI_Z, .maskCommand),
    ]
    func press(_ key: Int, _ flags: CGEventFlags) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
            e?.flags = flags; e?.post(tap: .cghidEventTap)
        }
    }
    func write(_ s: String) {
        for c in s {
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down), u = Array(String(c).utf16)
                e?.flags = []; e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); e?.post(tap: .cghidEventTap)
            }
        }
    }
    func move(_ p: CGPoint) { mouse(.mouseMoved, p, 0) }
    func click(_ p: CGPoint, again: Bool = false) {
        var n: Int64 = again ? 2 : 1
        if !again, let l = lastClick, l.t.timeIntervalSinceNow > -NSEvent.doubleClickInterval, hypot(l.p.x - p.x, l.p.y - p.y) < 6 { n = l.n + 1 }
        lastClick = (Date(), p, n)
        move(p); mouse(.leftMouseDown, p, n)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { self.mouse(.leftMouseUp, p, n) }
    }

    /// The page follows the hand: positive is right and down.
    func scroll(_ dx: Double, _ dy: Double) {
        rest.x += dx; rest.y += dy
        let x = rest.x.rounded(.towardZero), y = rest.y.rounded(.towardZero)
        guard x != 0 || y != 0 else { return }
        rest.x -= x; rest.y -= y
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)?.post(tap: .cghidEventTap)
    }
    func throwPage(_ vx: Double, _ vy: Double) {
        stopGlide()
        var v = CGPoint(x: abs(vx) < abs(vy) / 2 ? 0 : vx, y: abs(vy) < abs(vx) / 2 ? 0 : vy)
        guard hypot(v.x, v.y) > 250 else { return }
        glide = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
            self?.scroll(v.x / 60, v.y / 60)
            v.x *= 0.95; v.y *= 0.95
            if hypot(v.x, v.y) < 25 { self?.stopGlide() }
        }
    }
    func stopGlide() { glide?.invalidate(); glide = nil }

    /// Opens Mission Control, or closes it if it is open.
    func toggleOverview() {
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: c)
    }

    // MARK: Superwhisper

    var whisperRunning: Bool { whisper != nil }
    private var whisper: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.superduper.superwhisper").first }

    /// True while Superwhisper is using the microphone, however the recording was started.
    var recording: Bool {
        guard var pid = whisper?.processIdentifier else { return false }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var obj = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &obj) == noErr, obj != 0 else { return false }
        var on = UInt32(0); size = 4
        a.mSelector = kAudioProcessPropertyIsRunningInput
        return AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &on) == noErr && on != 0
    }
    /// Throws the recording away; false if Superwhisper did not. Escape does it, but after 30 seconds of talking Superwhisper asks first, and then Return does.
    @MainActor func discard() async -> Bool {
        press(kVK_Escape, [])
        for i in 0..<40 {
            try? await Task.sleep(for: .milliseconds(50))
            guard recording else { return true }
            if i % 5 == 4, asksToDiscard { press(kVK_Return, []) }   // never without the question on screen: Return could send what is in the box
        }
        return !recording
    }
    /// While it asks, its little window has a Continue button.
    private var asksToDiscard: Bool {
        guard let pid = whisper?.processIdentifier else { return false }
        func get(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, a as CFString, &v); return v }
        var todo = get(AXUIElementCreateApplication(pid), "AXWindows") as? [AXUIElement] ?? [], i = 0
        while i < todo.count, i < 300 {
            let e = todo[i]; i += 1
            if get(e, "AXRole") as? String == "AXButton", ["AXTitle", "AXDescription"].contains(where: { (get(e, $0) as? String)?.hasPrefix("Continue") == true }) { return true }
            todo += get(e, "AXChildren") as? [AXUIElement] ?? []
        }
        return false
    }
    func record(_ start: Bool) { tell("record/" + (start ? "start" : "stop")) }
    private func tell(_ what: String) {
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        NSWorkspace.shared.open(URL(string: "superwhisper://" + what)!, configuration: c)
    }

    /// The Superwhisper mode for commands. It has Auto paste off, so "close this" is not typed into whatever is open.
    static let commandMode = "meka-commands"
    private let whisperSettings = UserDefaults(suiteName: "com.superduper.superwhisper")
    /// Switches to the command mode, or back to the one used before. False if Superwhisper did not follow.
    @MainActor func useCommandMode(_ on: Bool) async -> Bool {
        let now = whisperSettings?.string(forKey: "activeModeKey")
        // Kept on disk, so dictation gets its mode back even if Meka Mode quits halfway.
        if on, let now, now != Self.commandMode { UserDefaults.standard.set(now, forKey: "dictationMode") }
        let want = on ? Self.commandMode : UserDefaults.standard.string(forKey: "dictationMode") ?? "default"
        if now == want { return true }
        tell("mode?key=" + want)
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(50))
            if whisperSettings?.string(forKey: "activeModeKey") == want { return true }
        }
        return false
    }
    private var recordings: String { (whisperSettings?.string(forKey: "appFolderDirectory") ?? NSHomeDirectory()) + "/superwhisper/recordings" }
    /// macOS asks before an app may read Documents. Better at launch than in the middle of a command.
    func askToRead() { let r = recordings; DispatchQueue.global().async { _ = try? FileManager.default.contentsOfDirectory(atPath: r) } }
    /// What was said in the recording that began at or after `start`. Superwhisper writes it down a moment after it stops.
    @MainActor func heard(since start: Date) async -> String? {
        let base = recordings
        for _ in 0..<200 {
            // Each recording is a folder named after the second it began.
            if let last = try? FileManager.default.contentsOfDirectory(atPath: base).compactMap(Int.init).max(), last >= Int(start.timeIntervalSince1970),
               let d = FileManager.default.contents(atPath: "\(base)/\(last)/meta.json"), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let s = (j["result"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}
