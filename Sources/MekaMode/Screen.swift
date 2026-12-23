import AppKit
import ApplicationServices
import MekaCore

/// Reads what is on screen through the accessibility system. Call only from `queue`.
final class ScreenReader: @unchecked Sendable {
    let queue = DispatchQueue(label: "meka.screen", qos: .userInteractive)
    var only: pid_t?   // checks: look at this app as if nothing covered it
    private var woken: [pid_t: String] = [:], lastBox: [pid_t: AXUIElement] = [:], kept: (pid: pid_t, box: AXUIElement)?, roused: [pid_t: (t: Date, tries: Int)] = [:]
    private static let browsers: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser",
        "org.mozilla.firefox", "org.torproject.torbrowser"]
    private static let clickable: Set<String> = ["AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXMenuItem", "AXMenuBarItem",
        "AXDisclosureTriangle", "AXIncrementor", "AXSlider", "AXDockItem", "AXTab", "AXSwitch", "AXRow"]
    private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
    private static let maybe: Set<String> = ["AXGroup", "AXImage", "AXCell", "AXStaticText"]

    init() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.2) }

    struct Node { var role = "", subrole = "", rect = CGRect.zero, enabled = true, label = "", kids: [AXUIElement] = [] }

    private func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
    private func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
        guard let v = value(e, a), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    func node(_ e: AXUIElement) -> Node? {
        let names = ["AXRole", "AXSubrole", "AXPosition", "AXSize", "AXEnabled", "AXTitle", "AXDescription", "AXChildren"]
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, names as CFArray, [], &out) == .success, let v = out as? [AnyObject], v.count == names.count else { return nil }
        var n = Node(), o = CGPoint.zero, s = CGSize.zero
        n.role = v[0] as? String ?? ""; n.subrole = v[1] as? String ?? ""
        if CFGetTypeID(v[2]) == AXValueGetTypeID() { AXValueGetValue(v[2] as! AXValue, .cgPoint, &o) }
        if CFGetTypeID(v[3]) == AXValueGetTypeID() { AXValueGetValue(v[3] as! AXValue, .cgSize, &s) }
        n.rect = CGRect(origin: o, size: s)
        n.enabled = v[4] as? Bool ?? true
        n.label = [v[5] as? String, v[6] as? String].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        n.kids = v[7] as? [AXUIElement] ?? []
        if ["AXTable", "AXOutline"].contains(n.role), let rows = value(e, "AXVisibleRows") as? [AXUIElement], !rows.isEmpty { n.kids = rows }
        return n
    }
    private func pressable(_ e: AXUIElement) -> Bool {
        var a: CFArray?
        return AXUIElementCopyActionNames(e, &a) == .success && (a as? [String] ?? []).contains("AXPress")
    }

    /// Chrome-based apps only describe their pages when asked.
    func wake(_ pid: pid_t) {
        guard woken[pid] == nil else { return }
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        let attr = Self.browsers.contains(id) ? "AXEnhancedUserInterface" : "AXManualAccessibility"
        // Ordinary apps refuse this and need nothing. "Not implemented" is what browsers answer while doing it.
        let refused = AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), attr as CFString, kCFBooleanTrue) == .attributeUnsupported
        woken[pid] = refused ? "" : attr
        if !refused { roused[pid] = (Date(), 0) }
    }
    /// These apps also stop describing their pages on their own after a while, and then need asking again.
    /// True if the page was missing. It takes the app two or three seconds to bring it back.
    @discardableResult func rouse(_ pid: pid_t, _ window: AXUIElement) -> Bool {
        guard let attr = woken[pid], !attr.isEmpty else { return false }
        var todo = [window], i = 0
        while i < todo.count, i < 80 {
            if let n = node(todo[i]) { if n.role == "AXWebArea" { roused[pid]?.tries = 0; return false }; todo += n.kids }
            i += 1
        }
        let last = roused[pid] ?? (.distantPast, 0)
        // A window that never has a page must not be nagged: wait longer each time.
        guard Date().timeIntervalSince(last.t) > min(60, 3 * pow(2, Double(last.tries))) else { return true }
        roused[pid] = (Date(), last.tries + 1)
        let app = AXUIElementCreateApplication(pid)
        for on in [kCFBooleanFalse, kCFBooleanTrue] { AXUIElementSetAttributeValue(app, attr as CFString, on!) }
        return true
    }
    /// Called now and then, so the page is already there when the hand comes up.
    func rouseFront() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        wake(pid)
        if let w = element(AXUIElementCreateApplication(pid), "AXFocusedWindow") { rouse(pid, w) }
    }
    /// Asked up front, because an app needs a second or so before it lists its buttons.
    func wakeVisible() { Set(windows().map(\.pid)).forEach(wake) }
    func restore() {
        for (pid, attr) in woken where !attr.isEmpty { AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), attr as CFString, kCFBooleanFalse) }
        woken = [:]
    }

    /// Windows front to back, without Meka Mode's own overlay.
    private var front: AXUIElement? { NSWorkspace.shared.frontmostApplication.map { AXUIElementCreateApplication($0.processIdentifier) } }
    private func windows() -> [(pid: pid_t, rect: CGRect)] {
        let all = CGDisplayBounds(CGMainDisplayID())
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), only == nil || only == pid, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  !["Window Server", "LARPdive"].contains(w[kCGWindowOwnerName as String] as? String),
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  // The Dock keeps an invisible window over the whole screen; it would hide everything below it.
                  (w[kCGWindowLayer as String] as? Int ?? 0) == 0 || !r.contains(all.insetBy(dx: 2, dy: 2)) else { return nil }
            return (pid, r)
        }
    }

    private func root(at p: CGPoint, _ wins: [(pid: pid_t, rect: CGRect)]) -> (AXUIElement, pid_t)? {
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier {
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(dock), Float(p.x), Float(p.y), &hit) == .success, let e = hit,
               value(e, "AXRole") as? String == "AXDockItem", let list = element(e, "AXParent") { return (list, 0) }
        }
        if !wins.contains(where: { $0.rect.contains(p) }), p.y < 40, let app = front, let bar = element(app, "AXMenuBar") { return (bar, 0) }
        for w in wins.filter({ $0.rect.contains(p) }).prefix(4) {
            wake(w.pid)
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(w.pid), Float(p.x), Float(p.y), &hit) == .success, var e = hit else { continue }
            let role = value(e, "AXRole") as? String ?? ""
            if !role.hasPrefix("AXMenu"), let win = element(e, "AXWindow") { return (win, w.pid) }
            for _ in 0..<80 {
                let r = value(e, "AXRole") as? String ?? ""
                if ["AXWindow", "AXSheet", "AXPopover", "AXMenu", "AXMenuBar"].contains(r) { break }
                guard let up = element(e, "AXParent"), value(up, "AXRole") as? String != "AXApplication" else { break }
                e = up
            }
            return (e, w.pid)
        }
        return nil
    }

    /// Check again before toggling, since the keyboard or trackpad can change the view between scans.
    /// A missing accessibility response is different from a closed overview.
    private func overviewDisplays() -> [AXUIElement]? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first?.processIdentifier,
              let kids = value(AXUIElementCreateApplication(pid), "AXChildren") as? [AXUIElement] else { return nil }
        return kids.filter { value($0, "AXIdentifier") as? String == "mc.display" }
    }
    func overviewVisible() -> Bool? { overviewDisplays().map { !$0.isEmpty } }

    /// The window thumbnails and desktops while Mission Control is open, otherwise nil.
    private func overview() -> [Target]? {
        guard let display = overviewDisplays()?.first, let all = node(display)?.kids else { return nil }
        var windows: [(space: Substring, rect: CGRect)] = [], out: [Target] = []
        for e in all {
            guard let n = node(e) else { continue }
            let id = value(e, "AXIdentifier") as? String ?? ""
            if n.role == "AXButton" { windows.append((id.split(separator: ".").last ?? "", n.rect)) }
            else if id == "mc.spaces" {
                for k in n.kids.compactMap(node) { out += (k.role == "AXList" ? k.kids.compactMap(node) : [k]).map { Target(rect: $0.rect) } }
            }
        }
        // A window from another desktop can be listed at full size on top of the rest: keep the desktop most of them are on.
        let space = Dictionary(grouping: windows, by: \.space).max { $0.value.count < $1.value.count }?.key
        return out + windows.filter { $0.space == space }.map { Target(rect: $0.rect) }
    }

    /// Everything clickable around a point.
    func targets(around aim: CGPoint, radius: Double) -> (found: [Target], overview: Bool) {
        if let o = overview() { return (o, true) }
        let wins = windows(), region = CGRect(x: aim.x - radius, y: aim.y - radius, width: radius * 2, height: radius * 2), end = Date().addingTimeInterval(0.3), d = radius * 0.7
        var roots: [(AXUIElement, pid_t)] = []
        for o in [(0, 0), (-d, 0), (d, 0), (0, -d), (0, d)] {
            if let r = root(at: CGPoint(x: aim.x + o.0, y: aim.y + o.1), wins), !roots.contains(where: { CFEqual($0.0, r.0) }) { roots.append(r) }
        }
        var found: [Target] = [], seen = 0
        for (start, pid) in roots {
            if pid != 0 { rouse(pid, start) }
            var todo = [start], i = 0
            while i < todo.count, seen < 2500, Date() < end {
                let e = todo[i]; i += 1; seen += 1
                guard let n = node(e) else { continue }
                let empty = n.rect.width < 1 || n.rect.height < 1
                if !empty, !n.rect.intersects(region) { continue }
                todo += n.kids
                guard !empty, n.enabled, n.rect.width >= 6, n.rect.height >= 6 else { continue }
                let text = Self.textRoles.contains(n.role)
                let small = n.rect.height < 140 && n.rect.width < (n.rect.height < 60 ? 900 : 420)   // list rows are wide and low
                guard text || (Self.clickable.contains(n.role) && (n.role != "AXRow" || n.rect.height < 90)) || (small && Self.maybe.contains(n.role) && pressable(e)) else { continue }
                let c = Picker.clickPoint(n.rect, aim)
                guard pid == 0 || wins.first(where: { $0.rect.contains(c) })?.pid == pid else { continue }   // covered by another app
                if found.contains(where: { abs($0.rect.midX - n.rect.midX) < 6 && abs($0.rect.midY - n.rect.midY) < 6 }) { continue }
                found.append(Target(rect: n.rect, isText: text, risky: n.subrole == "AXCloseButton" || isRisky(n.label)))
            }
        }
        return (found, false)
    }

    // MARK: for the model

    /// What the front window offers, in reading order from its structure, and where it is. In browsers only the page, not the toolbar.
    func list(_ pid: pid_t) -> (place: String, items: [Item]) {
        wake(pid)
        let app = AXUIElementCreateApplication(pid)
        guard let win = element(app, "AXFocusedWindow") ?? element(app, "AXMainWindow"), let frame = node(win) else { return ("", []) }
        if rouse(pid, win) { return (frame.label, []) }   // the page is on its way
        let end = Date().addingTimeInterval(1.5)
        var page: AXUIElement?, look = [win], j = 0
        while page == nil, j < look.count, j < 300 { if let n = node(look[j]) { if n.role == "AXWebArea" { page = look[j] }; look += n.kids }; j += 1 }
        var out: [Item] = [], seen = 0
        /// The words inside something that has no name itself.
        func inside(_ e: AXUIElement) -> String {
            var todo = [e], i = 0, s: [String] = []
            while i < todo.count, i < 60, s.joined().count < 100 {
                let x = todo[i]; i += 1
                guard let n = node(x) else { continue }
                let w = n.role == "AXStaticText" ? value(x, "AXValue") as? String ?? n.label : i > 1 ? n.label : ""
                if w.isEmpty { todo.insert(contentsOf: n.kids, at: i) } else if s.last != w { s.append(w) }
            }
            return s.joined(separator: " ")
        }
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 70, seen < 5000, out.count < 170, Date() < end, let n = node(e) else { return }
            seen += 1
            if n.rect.width >= 1, n.rect.height >= 1, !n.rect.intersects(frame.rect) { return }
            let text = Self.textRoles.contains(n.role), title = n.role == "AXHeading", shown = frame.rect.contains(CGPoint(x: n.rect.midX, y: n.rect.midY)) && n.rect.width >= 6 && n.rect.height >= 6
            if shown, n.enabled, n.subrole != "AXSecureTextField", text || title || Self.clickable.contains(n.role) || Self.maybe.contains(n.role) && n.rect.height < 200 && pressable(e) {
                var l = n.label.isEmpty ? inside(e) : n.label
                if text { l = [l.isEmpty ? value(e, "AXPlaceholderValue") as? String ?? "" : l, (value(e, "AXValue") as? String).map { $0.isEmpty ? "" : "(contains: \($0.prefix(40)))" } ?? ""].joined(separator: " ") }
                l = String(l.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(110))
                let kind = text ? n.subrole == "AXSearchField" ? "search box" : "text box" : title ? "heading" : n.role == "AXLink" ? "link" : n.role == "AXRow" ? "row" : "button"
                if !l.isEmpty || text, !out.contains(where: { $0.label == l && abs($0.rect.midY - n.rect.midY) < 30 && abs($0.rect.midX - n.rect.midX) < 60 }) { out.append(Item(kind, l, n.rect, isText: text)) }
            }
            n.kids.forEach { walk($0, depth + 1) }
        }
        walk(page ?? win, 0)
        let url = page.flatMap { value($0, "AXURL") as? URL }.map { " " + ($0.host ?? "") + $0.path } ?? ""
        return (frame.label + url, out)
    }

    // MARK: text boxes

    enum Box { case ready(CGRect), click(CGRect), none }

    private func isBox(_ n: Node) -> Bool { Self.textRoles.contains(n.role) && n.subrole != "AXSecureTextField" && n.enabled && n.rect.width > 40 && n.rect.height > 10 }
    private func focused(_ app: AXUIElement) -> (AXUIElement, Node)? {
        guard let e = element(app, "AXFocusedUIElement"), let n = node(e), isBox(n) else { return nil }
        return (e, n)
    }

    /// Remembers the text box with the cursor in it.
    func keepBox() { kept = NSWorkspace.shared.frontmostApplication.flatMap { a in focused(AXUIElementCreateApplication(a.processIdentifier)).map { (a.processIdentifier, $0.0) } } }
    /// Whether the cursor is in a text box, after putting it back in the kept one if need be. Never true for anything else: what follows deletes.
    func backToBox() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let app = AXUIElementCreateApplication(pid)
        if focused(app) != nil { return true }
        guard let k = kept, k.pid == pid, let n = node(k.box), isBox(n) else { return false }
        AXUIElementSetAttributeValue(k.box, "AXFocused" as CFString, kCFBooleanTrue); usleep(80_000)
        return focused(app).map { CFEqual($0.0, k.box) } ?? false
    }
    /// The box to talk into: the one with the cursor, then the last one used in this app, then the main one in the window.
    func guessBox() -> Box {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return .none }
        wake(pid)
        let app = AXUIElementCreateApplication(pid)
        if let (e, n) = focused(app) { lastBox[pid] = e; return .ready(n.rect) }
        var pick: (e: AXUIElement, r: CGRect)?
        if let e = lastBox[pid], let n = node(e), isBox(n) { pick = (e, n.rect) }
        if pick == nil, let win = element(app, "AXFocusedWindow"), let area = node(win)?.rect {
            for _ in 0..<12 where rouse(pid, win) { usleep(250_000) }
            var todo: [(AXUIElement, Bool)] = [(win, false)], i = 0, best = -1.0
            let end = Date().addingTimeInterval(0.8)
            while i < todo.count, i < 6000, Date() < end {
                let (e, web) = todo[i]; i += 1
                guard let n = node(e) else { continue }
                if n.rect.width >= 1, n.rect.height >= 1, !n.rect.intersects(area) { continue }
                let inWeb = web || n.role == "AXWebArea"
                todo += n.kids.map { ($0, inWeb) }
                guard isBox(n), area.contains(CGPoint(x: n.rect.midX, y: n.rect.midY)) else { continue }
                // Big, low down, multi-line and inside the page beats an address bar.
                let s = min(300, n.rect.width * n.rect.height / 400) + (n.rect.midY - area.minY) / area.height * 150 + (n.role == "AXTextArea" ? 100 : 0) + (inWeb ? 500 : 0)
                if s > best { best = s; pick = (e, n.rect) }
            }
        }
        guard let p = pick else { return .none }
        lastBox[pid] = p.e
        AXUIElementSetAttributeValue(p.e, "AXFocused" as CFString, kCFBooleanTrue)
        usleep(80_000)
        return focused(app) == nil ? .click(p.r) : .ready(p.r)
    }
}
