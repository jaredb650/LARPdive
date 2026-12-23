import AppKit
import MekaCore

/// Click-through drawing above everything on the main display.
final class Overlay {
    let canvas = CALayer()
    private let win: NSPanel, box = CAShapeLayer(), ink = CAShapeLayer()
    private let focus: FocusHUD, card: AskCard
    let larp: Larp
    /// Where a point in the camera picture is on the screen.
    var place: (P) -> CGPoint = { _ in .zero }
    private let panel = CALayer(), idle = CALayer(), bones = CAShapeLayer(), title = CATextLayer(), text = CATextLayer(), bar = CALayer()
    let size: CGSize
    private static let panelSize = CGSize(width: 310, height: 82)

    init() {
        let f = NSScreen.screens[0].frame; size = f.size
        win = NSPanel(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        win.level = .screenSaver; win.isOpaque = false; win.backgroundColor = .clear; win.hasShadow = false
        win.ignoresMouseEvents = true; win.hidesOnDeactivate = false
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView(frame: CGRect(origin: .zero, size: f.size)); v.wantsLayer = true; win.contentView = v
        // AppKit resets the flip on a view's own layer, so the top-left origin lives on a layer inside it.
        canvas.frame = v.bounds; canvas.isGeometryFlipped = true; v.layer?.addSublayer(canvas)
        canvas.addSublayer(ink)
        focus = FocusHUD(on: canvas)
        card = AskCard(on: f.size, scale: NSScreen.screens[0].backingScaleFactor)
        let free = NSScreen.screens[0].visibleFrame
        larp = Larp(on: canvas, area: CGRect(x: 0, y: f.maxY - free.maxY, width: f.width, height: free.height), scale: NSScreen.screens[0].backingScaleFactor)
        ink.fillColor = nil; ink.lineWidth = 5; ink.lineCap = .round; ink.lineJoin = .round
        box.fillColor = nil; box.lineWidth = 2; box.strokeColor = NSColor.systemGreen.cgColor
        canvas.addSublayer(box)
        let scale = NSScreen.screens[0].backingScaleFactor
        panel.frame = CGRect(origin: CGPoint(x: f.width - Self.panelSize.width - 20, y: f.height - Self.panelSize.height - 90), size: Self.panelSize)
        panel.backgroundColor = NSColor(srgbRed: 0.065, green: 0.08, blue: 0.105, alpha: 0.94).cgColor
        panel.cornerRadius = 19; panel.cornerCurve = .continuous
        panel.borderWidth = 1; panel.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
        panel.shadowOpacity = 0.23; panel.shadowRadius = 10; panel.shadowOffset = CGSize(width: 0, height: 4)
        panel.shadowPath = CGPath(roundedRect: panel.bounds, cornerWidth: 19, cornerHeight: 19, transform: nil)
        let tile = CALayer()
        tile.frame = CGRect(x: 10, y: 10, width: 72, height: 62)
        tile.backgroundColor = NSColor(white: 1, alpha: 0.065).cgColor
        tile.cornerRadius = 12; tile.cornerCurve = .continuous; tile.masksToBounds = true
        bones.fillColor = nil; bones.lineWidth = 1.6; bones.lineCap = .round; bones.lineJoin = .round
        bar.anchorPoint = .zero; bar.cornerRadius = 1
        let symbol = NSImage(systemSymbolName: "hand.raised", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 28, weight: .light))?
            .withSymbolConfiguration(.init(paletteColors: [.lightGray]))
        idle.frame = tile.bounds.insetBy(dx: 16, dy: 14); idle.contentsGravity = .resizeAspect; idle.contentsScale = scale
        idle.contents = symbol; idle.opacity = 0.65
        tile.addSublayer(idle)
        tile.addSublayer(bones); tile.addSublayer(bar)
        title.frame = CGRect(x: 96, y: 14, width: 202, height: 15)
        title.fontSize = 11; title.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        text.frame = CGRect(x: 96, y: 33, width: 202, height: 47)
        text.fontSize = 13; text.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        text.isWrapped = true; text.foregroundColor = .white
        text.contentsScale = scale; title.contentsScale = scale
        [tile, title, text].forEach(panel.addSublayer)
        canvas.addSublayer(panel)
        canvas.addSublayer(card)
    }
    func show(_ on: Bool) { if on { win.orderFrontRegardless() } else { win.orderOut(nil) }; larp.run(on) }
    var larping: Bool {
        get { larp.on }
        set { quietly { larp.engage(newValue); Self.dress(panel, 19, newValue); Self.dress(card, 22, newValue) } }
    }
    private static func dress(_ l: CALayer, _ radius: CGFloat, _ larp: Bool) {
        l.cornerRadius = larp ? 4 : radius; l.borderWidth = larp ? 1.5 : 1
        l.borderColor = (larp ? NSColor(srgbRed: 0.35, green: 0.92, blue: 1, alpha: 0.9) : NSColor(white: 1, alpha: 0.16)).cgColor
    }

    private func quietly(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }
    static func outline(_ rects: [CGRect]) -> CGPath {
        let p = CGMutablePath()
        for r in rects { let q = r.insetBy(dx: -3, dy: -3), k = min(8, q.height / 2, q.width / 2); p.addRoundedRect(in: q, cornerWidth: k, cornerHeight: k) }
        return p
    }
    func track(_ center: CGPoint?, radius: Double, aim: CGPoint?, dot: Bool = false, recording: Bool = false,
               hold: Double = 0, near: [Target] = [], pick: Target? = nil) {
        quietly {
            focus.update(center: center, radius: radius, aim: aim, dot: dot, recording: recording,
                         hold: hold, targets: near, selected: pick)
            larp.track(center, radius: radius, aim: aim, dot: dot)
        }
    }

    func flash(at p: CGPoint, confirmation: CGRect? = nil) {
        quietly { focus.flash(at: p, confirmation: confirmation); larp.strike(p, warning: confirmation != nil) }
    }
    /// The line the finger draws in the air: red while recording, green when understood, grey when not.
    func ink(_ line: [CGPoint], _ color: NSColor) {
        quietly {
            let p = CGMutablePath(); if line.count > 1 { p.addLines(between: line) }
            ink.path = p; ink.strokeColor = color.cgColor
        }
    }
    func ask(_ said: String, _ lines: [String], up: Bool?, hold: Double, loading: Double? = nil) { quietly { card.show(said, lines, up: up, hold: hold, loading: loading) }; larp.ask(lines, simple: loading != nil) }
    func askDone() { quietly { card.isHidden = true }; larp.ask(nil, simple: false) }
    func talkBox(_ r: CGRect?) { quietly { box.path = r.map { Self.outline([$0]) } } }
    func status(_ s: String, heading: String = "LARPdive", accent: NSColor = FocusHUD.amber) {
        quietly {
            let name = heading.uppercased()
            if text.string as? String != s || title.string as? String != name { larp.status(heading, s) }
            if text.string as? String != s { text.string = s }
            if title.string as? String != name { title.string = name }
            title.foregroundColor = accent.cgColor
            bar.backgroundColor = accent.cgColor
            bones.strokeColor = accent.cgColor
        }
    }
    func hand(_ h: Hand?, all: [Hand]) {
        quietly {
            larp.hands(all, steering: h, place)
            bar.frame = CGRect(x: 9, y: 54, width: 54 * (h.flatMap(Features.init)?.openness ?? 0), height: 2)
            let p = CGMutablePath()
            // Keep the hands in camera order, but fit their joints into the compact preview.
            let joints = all.flatMap { h in h.pts.indices.compactMap { h.conf[$0] > 0.2 ? h.pts[$0] : nil } }
            idle.isHidden = !joints.isEmpty
            guard !joints.isEmpty else { bones.path = nil; return }
            let xs = joints.map(\.x), ys = joints.map(\.y)
            let x = xs.min()!, y = ys.min()!, w = xs.max()! - x, height = ys.max()! - y
            let scale = min(180, 60 / max(w, 0.01), 40 / max(height, 0.01))
            for h in all {
                func at(_ i: Int) -> CGPoint {
                    CGPoint(x: 36 + (h.pts[i].x - x - w/2) * scale, y: 27 + (h.pts[i].y - y - height/2) * scale)
                }
                for chain in [[0, 1, 2, 3, 4], [0, 5, 6, 7, 8], [9, 10, 11, 12], [13, 14, 15, 16], [0, 17, 18, 19, 20], [5, 9, 13, 17]] {
                    let good = chain.filter { h.conf[$0] > 0.2 }
                    if let a = good.first { p.move(to: at(a)); good.dropFirst().forEach { p.addLine(to: at($0)) } }
                }
            }
            bones.path = p
        }
    }
}
