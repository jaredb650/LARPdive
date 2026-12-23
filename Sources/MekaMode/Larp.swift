import AppKit
import MekaCore

/// Draws the art for LARP mode. The origin is the middle of the picture, y points down, angles are degrees.
private struct Pen {
    let c: CGContext
    static let cyan = NSColor(srgbRed: 0.35, green: 0.92, blue: 1, alpha: 1), blue = NSColor(srgbRed: 0.12, green: 0.48, blue: 1, alpha: 1)
    static let red = NSColor(srgbRed: 1, green: 0.14, blue: 0.24, alpha: 1), pink = NSColor(srgbRed: 1, green: 0.62, blue: 0.6, alpha: 1)

    /// A sharp picture with a glow around it. Painted once, so spinning it costs next to nothing.
    static func art(_ size: CGSize, _ scale: CGFloat, glow: NSColor, _ draw: (Pen) -> Void) -> CGImage {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        func paper() -> CGContext { CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! }
        let c = paper(), out = paper(), all = CGRect(x: 0, y: 0, width: w, height: h)
        c.translateBy(x: Double(w) / 2, y: Double(h) / 2); c.scaleBy(x: scale, y: -scale)
        let was = NSGraphicsContext.current; NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        draw(Pen(c: c)); NSGraphicsContext.current = was
        let sharp = c.makeImage()!
        for blur in [9.0, 3.0] { out.setShadow(offset: .zero, blur: blur * scale, color: glow.cgColor); out.draw(sharp, in: all) }
        return out.makeImage()!
    }
    func arc(_ r: Double, _ from: Double = 0, _ span: Double = 360, _ width: Double, _ color: NSColor) {
        c.setStrokeColor(color.cgColor); c.setLineWidth(width)
        c.addArc(center: .zero, radius: r, startAngle: from * .pi / 180, endAngle: (from + span) * .pi / 180, clockwise: false); c.strokePath()
    }
    func ticks(_ n: Int, _ r: Double, _ length: Double, _ width: Double, _ color: NSColor, long: Int = 0) {
        c.setStrokeColor(color.cgColor); c.setLineWidth(width)
        for i in 0..<n {
            let a = Double(i) / Double(n) * 2 * .pi, l = long > 0 && i % long == 0 ? length * 2 : length
            c.move(to: CGPoint(x: r * cos(a), y: r * sin(a))); c.addLine(to: CGPoint(x: (r - l) * cos(a), y: (r - l) * sin(a)))
        }
        c.strokePath()
    }
    func line(_ p: [CGPoint], _ width: Double, _ color: NSColor) { c.setStrokeColor(color.cgColor); c.setLineWidth(width); c.addLines(between: p); c.strokePath() }
    /// Words around a circle.
    func round(_ s: String, _ r: Double, _ font: NSFont, _ color: NSColor) {
        for (i, ch) in s.enumerated() {
            c.saveGState(); c.rotate(by: Double(i) / Double(s.count) * 2 * .pi)
            NSAttributedString(string: String(ch), attributes: [.font: font, .foregroundColor: color]).draw(at: CGPoint(x: 0, y: -r)); c.restoreGState()
        }
    }
    /// Six rings that look like they mean something, from the outside in. Each is spun on its own.
    static func dial(_ r: Double, _ main: NSColor, _ hot: NSColor, _ words: String) -> [(Pen) -> Void] {
        let dim = main.withAlphaComponent(0.4)
        return [
            { $0.arc(r, 0, 360, 1, dim); $0.ticks(180, r, 5, 1, main, long: 5); $0.arc(r - 18, 20, 62, 9, hot); $0.arc(r - 18, 88, 14, 9, hot.withAlphaComponent(0.5)); $0.arc(r - 18, 200, 95, 3, main) },
            { for i in 0..<72 where i % 18 != 17 { $0.arc(r * 0.84, Double(i) * 5, 3.4, 13, i % 24 < 9 ? main : main.withAlphaComponent(0.18)) } },
            { $0.round(words, r * 0.765, Larp.mono(9), main); $0.arc(r * 0.70, 0, 360, 0.7, dim) },
            { for i in 0..<3 { $0.arc(r * 0.655, Double(i) * 120, 74, 5, i == 0 ? hot : main) }; $0.ticks(90, r * 0.62, 4, 1, dim) },
            { $0.arc(r * 0.55, 10, 130, 1.5, main); $0.arc(r * 0.55, 190, 130, 1.5, main); $0.ticks(12, r * 0.58, 9, 2, hot) },
        ]
    }
}

/// LARP mode: everything a film hacker needs on screen and nobody else does. The numbers and graphs are really this Mac's. It sits under the real controls, leaves the middle of the
/// screen free, and anything the hand or mouse comes near fades out of the way.
final class Larp {
    static let night = NSColor(srgbRed: 0.01, green: 0.04, blue: 0.09, alpha: 0.8)
    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }
    static func wide(_ size: CGFloat, _ weight: NSFont.Weight = .bold) -> NSFont { .systemFont(ofSize: size, weight: weight, width: .expanded) }
    private let root = CALayer(), stage = CALayer(), screen: CGSize, area: CGRect, k: Double, scale: CGFloat
    private var widgets: [(layer: CALayer, frame: CGRect)] = [], clock: Timer?, tick = 0
    private let zone = CALayer(), sight = CALayer(), across = CALayer(), down = CALayer(), spot = CATextLayer(), shock = CALayer(), shout = CATextLayer()
    private let bones = CAShapeLayer(), glow = CAShapeLayer(), joints = CAShapeLayer(), web = CAShapeLayer(), beam = CAShapeLayer(), tags = [CATextLayer(), CATextLayer()]
    private let stats = CATextLayer(), threat = CATextLayer(), swarm = CATextLayer(), terminal = CATextLayer()
    private static let time: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss"; return f }()
    private let vitals = Vitals(), eaters = CATextLayer()
    private var vital = Vitals.Now(), facts: [String] = [], bars: [CALayer] = []
    private lazy var graphs = [Graph("CPU", Pen.cyan, top: 1, scale: scale), Graph("GPU", Pen.red, top: 1, scale: scale), Graph("MEMORY", Pen.cyan, top: 1, scale: scale),
                               Graph("DOWNLOAD", Pen.cyan, top: nil, scale: scale), Graph("UPLOAD", Pen.red, top: nil, scale: scale), Graph("LOAD", Pen.red, top: nil, scale: scale)]
    private lazy var hogs = Graph("CPU HOGS", Pen.red, top: 1, scale: scale)
    private var lines: [(String, Bool)] = [], cursor: CGPoint?, aiming = false, pointing = false
    private(set) var on = false
    var micLive: () -> Bool = { false }
    lazy var noise: Noise = { let n = Noise(); n.micLive = { [unowned self] in micLive() }; return n }()   // not before it is needed; most days it never is
    private let caption = CATextLayer()
    private var said: [String: Double] = [:], asked: [String] = [], mood = "", remarked = "", beepedAt = CGPoint.zero, beeped = 0.0, seen = 0
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// `area` is the screen without the menu bar and the Dock. Everything is laid out for a 1117 high screen and scaled.
    init(on canvas: CALayer, area full: CGRect, scale s: CGFloat) {
        screen = canvas.bounds.size; k = min(screen.height / 1117, screen.width / 1500); scale = s
        area = full.applying(CGAffineTransform(scaleX: 1 / k, y: 1 / k))
        root.frame = canvas.bounds; root.isHidden = true; canvas.insertSublayer(root, at: 0)
    }

    // MARK: parts

    private func picture(_ size: CGSize, glow: NSColor, _ draw: (Pen) -> Void) -> CALayer {
        let l = CALayer(); l.bounds.size = size; l.contentsScale = scale; l.contents = Pen.art(size, scale * min(1.5, max(1, k)), glow: glow, draw); return l
    }
    private func forever(_ l: CALayer, _ key: String, _ from: Double, _ to: Double, _ secs: Double, back: Bool = false) {
        if calm { return }
        let a = CABasicAnimation(keyPath: key); a.fromValue = from; a.toValue = to; a.duration = secs; a.repeatCount = .infinity; a.autoreverses = back
        a.isRemovedOnCompletion = false; a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); l.add(a, forKey: key)
    }
    private func once(_ l: CALayer, _ key: String, _ values: [Double], _ secs: Double, after: Double = 0) {
        let a = CAKeyframeAnimation(keyPath: key); a.values = values; a.duration = secs; a.beginTime = CACurrentMediaTime() + after; a.fillMode = .backwards
        a.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeOut) }; l.add(a, forKey: key + "once")
    }
    private func dial(_ r: Double, _ main: NSColor, _ hot: NSColor, _ words: String) -> CALayer {
        let d = CALayer(), back = CALayer(); back.bounds.size = CGSize(width: 2 * r, height: 2 * r); back.cornerRadius = r; back.backgroundColor = Self.night.withAlphaComponent(0.42).cgColor; d.addSublayer(back)
        for (ring, secs) in zip(Pen.dial(r, main, hot, words), [60.0, -38, 90, -9, 22]) {
            let l = picture(CGSize(width: 2 * r + 40, height: 2 * r + 40), glow: main, ring); d.addSublayer(l)
            forever(l, "transform.rotation.z", 0, secs > 0 ? 2 * .pi : -2 * .pi, abs(secs))
        }
        return d
    }
    private func text(_ l: CATextLayer, _ f: CGRect, _ align: CATextLayerAlignmentMode = .left) -> CATextLayer {
        l.frame = f; l.contentsScale = scale * max(1, k); l.alignmentMode = align; l.isWrapped = false; return l
    }
    private func label(_ s: String, _ f: CGRect, _ font: NSFont, _ color: NSColor, _ align: CATextLayerAlignmentMode = .left) -> CATextLayer {
        let l = text(CATextLayer(), f, align); l.string = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]); return l
    }
    /// Something that slides past without an end: the picture twice, moved along by its own width.
    private func belt(_ f: CGRect, step: Double, secs: Double, glow: NSColor, _ draw: (Pen) -> Void) -> CALayer {
        let clip = CALayer(), run = CALayer(); clip.frame = f; clip.masksToBounds = true
        let first = picture(CGSize(width: step, height: f.height), glow: glow, draw)
        for i in 0...Int(ceil(f.width / step)) {
            let l = CALayer(); l.contents = first.contents; l.frame = CGRect(x: Double(i) * step, y: 0, width: step, height: f.height); run.addSublayer(l)
        }
        clip.addSublayer(run); forever(run, "position.x", 0, -step, secs)
        return clip
    }
    private func widget(_ frame: CGRect, _ parts: [CALayer]) {
        let w = CALayer(); w.frame = stage.bounds; w.anchorPoint = CGPoint(x: frame.midX / stage.bounds.width, y: frame.midY / stage.bounds.height); w.position = CGPoint(x: frame.midX, y: frame.midY)
        parts.forEach(w.addSublayer); stage.addSublayer(w); widgets.append((w, frame))
    }
    /// A dark plate so small words stay readable on a white page.
    private func plate(_ f: CGRect, _ color: NSColor) -> CALayer {
        let l = CALayer(); l.frame = f; l.backgroundColor = NSColor(srgbRed: 0.01, green: 0.04, blue: 0.09, alpha: 0.5).cgColor
        l.borderColor = color.withAlphaComponent(0.45).cgColor; l.borderWidth = 1; l.cornerRadius = 3; return l
    }

    // MARK: the whole set

    private func build() {
        let W = screen.width / k, H = screen.height / k, cyan = Pen.cyan, red = Pen.red
        stage.bounds.size = CGSize(width: W, height: H); stage.anchorPoint = .zero; stage.position = .zero; stage.transform = CATransform3DMakeScale(k, k, 1)
        // A little dark at the very edges only. Whatever is behind has to stay readable.
        let shade = CAGradientLayer(); shade.type = .radial; shade.frame = root.bounds; shade.startPoint = CGPoint(x: 0.5, y: 0.5); shade.endPoint = CGPoint(x: 1.12, y: 1.18)
        shade.colors = [0, 0.04, 0.22, 0.5].map { NSColor(srgbRed: 0, green: 0.02, blue: 0.07, alpha: $0).cgColor }; shade.locations = [0, 0.48, 0.80, 1]
        root.addSublayer(shade)
        let sweep = CAGradientLayer(); sweep.frame = CGRect(x: 0, y: -140, width: screen.width, height: 140)
        sweep.colors = [cyan.withAlphaComponent(0).cgColor, cyan.withAlphaComponent(0.13).cgColor]; root.addSublayer(sweep)
        forever(sweep, "position.y", -70, screen.height * 1.8, 9)
        root.addSublayer(stage)

        // Left, blue: a dial half off the screen, with numbers in its hub.
        let ly = area.minY + 290, left = dial(250, cyan, red, "SYNERGY ALIGNMENT MATRIX // DO NOT TOUCH // QUANTUM VIBE COUPLING NOMINAL // MOAT NOT FOUND // ")
        left.position = CGPoint(x: 40, y: ly)
        widget(CGRect(x: 0, y: ly - 250, width: 290, height: 500), [left, text(stats, CGRect(x: 14, y: ly - 74, width: 150, height: 160))])
        // Right, red.
        let ry = area.minY + 545, right = dial(200, red, cyan, "THREAT LEVEL: LINKEDIN // THOUGHT LEADER DETECTED // ENGAGEMENT BAIT ARMED // ")
        right.position = CGPoint(x: W - 30, y: ry)
        widget(CGRect(x: W - 230, y: ry - 200, width: 230, height: 400), [right, text(threat, CGRect(x: W - 134, y: ry - 48, width: 122, height: 110), .right)])
        globe(CGPoint(x: W - 165, y: area.minY + 165))
        // The terminal takes the words of the real status panel too, dressed up.
        let term = CGRect(x: 16, y: area.maxY - 340, width: 372, height: 268)
        widget(term, [plate(term, cyan), label("ROOT@LARPDIVE — MAINFRAME.SH", CGRect(x: 28, y: term.minY + 9, width: 350, height: 16), Self.wide(10.5), cyan),
                      text(terminal, CGRect(x: 28, y: term.minY + 32, width: 350, height: 230))])
        // Top: a compass that points nowhere.
        let top = CGRect(x: W / 2 - 330, y: area.minY + 8, width: 660, height: 78)
        let tape = belt(CGRect(x: top.minX, y: top.minY, width: 660, height: 42), step: 720, secs: 40, glow: cyan) { p in
            for i in 0..<72 {
                let x = Double(i) * 10 - 355
                p.line([CGPoint(x: x, y: -14), CGPoint(x: x, y: i % 6 == 0 ? -2 : -9)], 1, i % 6 == 0 ? cyan : cyan.withAlphaComponent(0.5))
                if i % 6 == 0 { NSAttributedString(string: String(format: "%03d", i * 5), attributes: [.font: Self.mono(10, .bold), .foregroundColor: i % 18 == 0 ? red : cyan]).draw(at: CGPoint(x: x - 9, y: 1)) }
            }
        }
        let title = label("LARP MODE ENGAGED", CGRect(x: top.minX, y: top.minY + 44, width: 660, height: 26), Self.wide(17, .black), .white, .center)
        title.shadowColor = red.cgColor; title.shadowOpacity = 1; title.shadowRadius = 7; title.shadowOffset = .zero; title.shouldRasterize = true; title.rasterizationScale = scale * max(1, k)
        let back = plate(top.insetBy(dx: 0, dy: -2), cyan); widget(top, [back, tape, title])
        stage.addSublayer(text(caption, CGRect(x: W / 2 - 500, y: top.maxY + 12, width: 1000, height: 24), .center))   // for whoever watches without sound
        // Bottom: a heartbeat, and the call to action.
        let low = CGRect(x: W / 2 - 390, y: area.maxY - 112, width: 780, height: 100)
        let beat = belt(CGRect(x: low.minX, y: low.minY + 4, width: 780, height: 58), step: 260, secs: 2.6, glow: red) { p in
            p.line([(-130, 8), (-60, 8), (-50, 2), (-40, 8), (-22, 8), (-14, 14), (-4, -22), (6, 22), (14, 8), (34, 8), (46, -2), (58, 8), (130, 8)].map { CGPoint(x: $0.0, y: $0.1) }, 1.8, red)
        }
        let cry = "COMMENT “LARP” FOR THE GITHUB LINK  ◆  I BUILT THIS WITH 47 AGENTS  ◆  RIP SOFTWARE ENGINEERS  ◆  THIS CHANGES EVERYTHING  ◆  NOBODY IS TALKING ABOUT THIS  ◆  "
        let run = NSAttributedString(string: cry, attributes: [.font: Self.wide(13, .heavy), .foregroundColor: cyan]), long = ceil(run.size().width)
        widget(low, [plate(low, red), beat, label("FOUNDER HEART RATE", CGRect(x: low.minX + 10, y: low.minY + 7, width: 300, height: 14), Self.wide(9), red),
                     belt(CGRect(x: low.minX, y: low.minY + 68, width: 780, height: 26), step: long, secs: 26, glow: Pen.blue) { _ in run.draw(at: CGPoint(x: -long / 2, y: -9)) }])
        // Every core of the processor, above the real status panel.
        let box = CGRect(x: W - 330, y: area.maxY - 260, width: 310, height: 92), n = ProcessInfo.processInfo.processorCount, wide = 294 / Double(n)
        bars = (0..<n).map { i in
            let b = CALayer(); b.anchorPoint = CGPoint(x: 0.5, y: 1); b.bounds.size = CGSize(width: wide * 0.62, height: 58); b.position = CGPoint(x: box.minX + 8 + (Double(i) + 0.5) * wide, y: box.maxY - 7)
            b.backgroundColor = Pen.blue.blended(withFraction: Double(i) / Double(n), of: red)!.cgColor; b.transform = CATransform3DMakeScale(1, 0.03, 1); return b
        }
        widget(box, [plate(box, red), label("\(n) CORES // LIVE LOAD", CGRect(x: box.minX + 10, y: box.minY + 8, width: 250, height: 14), Self.wide(9), red)] + bars)
        for g in graphs { stage.addSublayer(g.layer) }
        let hog = CGRect(origin: .zero, size: Graph.size); hogs.layer.addSublayer(text(eaters, hog.insetBy(dx: 8, dy: 0).offsetBy(dx: 0, dy: 32))); stage.addSublayer(hogs.layer)
        hands()
    }

    /// A wire globe over a turning plate. Real 3D, done by the window server.
    private func globe(_ c: CGPoint) {
        let r = 92.0, tilt = CATransformLayer(), spin = CATransformLayer(), size = CGSize(width: 2 * r + 24, height: 2 * r + 24)
        let ring = Pen.art(size, scale, glow: Pen.blue) { $0.arc(r, 0, 360, 1.3, Pen.cyan) }
        func hoop(_ t: CATransform3D, on parent: CALayer, _ alpha: Float) { let l = CALayer(); l.bounds.size = size; l.contents = ring; l.transform = t; l.opacity = alpha; parent.addSublayer(l) }
        for i in 0..<7 { hoop(CATransform3DMakeRotation(Double(i) * .pi / 7, 0, 1, 0), on: spin, 0.7) }
        for a in [-55.0, -28, 0, 28, 55] {
            let f = a * .pi / 180
            hoop(CATransform3DScale(CATransform3DRotate(CATransform3DMakeTranslation(0, r * sin(f), 0), .pi / 2, 1, 0, 0), cos(f), cos(f), 1), on: spin, a == 0 ? 1 : 0.55)
        }
        for _ in 0..<26 {   // agents, allegedly
            let a = Double.random(in: 0..<2 * .pi), f = Double.random(in: -1.1...1.1), l = CALayer(), s = Double.random(in: 4...8)
            l.bounds.size = CGSize(width: s, height: s); l.cornerRadius = s / 2; l.backgroundColor = Pen.red.cgColor
            l.transform = CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeRotation(a, 0, 1, 0), f, 1, 0, 0), 0, 0, r); spin.addSublayer(l)
        }
        forever(spin, "transform.rotation.y", 0, 2 * .pi, 16)
        tilt.position = c; tilt.transform = CATransform3DRotate(CATransform3DMakeRotation(0.3, 0, 0, 1), -0.38, 1, 0, 0); tilt.addSublayer(spin)
        let base = CATransformLayer(); base.position = CGPoint(x: c.x, y: c.y + r + 24); base.transform = CATransform3DMakeRotation(1.32, 1, 0, 0)
        for (radius, secs, color) in [(128.0, 14.0, Pen.cyan), (96, -9, Pen.red)] {
            let l = picture(CGSize(width: 290, height: 290), glow: color) { $0.arc(radius, 0, 250, 5, color); $0.arc(radius, 262, 80, 5, color.withAlphaComponent(0.4)); $0.ticks(60, radius - 8, 9, 2, color) }
            forever(l, "transform.rotation.z", 0, secs > 0 ? 2 * .pi : -2 * .pi, abs(secs)); base.addSublayer(l)
        }
        widget(CGRect(x: c.x - 145, y: c.y - 120, width: 290, height: 290), [base, tilt, plate(CGRect(x: c.x - 112, y: c.y + r + 58, width: 224, height: 48), Pen.cyan), text(swarm, CGRect(x: c.x - 145, y: c.y + r + 62, width: 290, height: 50), .center)])
    }

    /// What follows the hands. Laid over the dials, in real screen points.
    private func hands() {
        for (l, w, c) in [(web, 0.8, Pen.blue.withAlphaComponent(0.5)), (beam, 1, Pen.red.withAlphaComponent(0.7)), (glow, 8, Self.night.withAlphaComponent(0.55)), (bones, 1.8, Pen.cyan), (joints, 1.4, Pen.red)] {
            l.fillColor = nil; l.lineWidth = w; l.strokeColor = c.cgColor; l.lineCap = .round; l.lineJoin = .round; root.addSublayer(l)
        }
        web.fillColor = Pen.blue.withAlphaComponent(0.07).cgColor
        for l in [across, down] { l.backgroundColor = Pen.cyan.withAlphaComponent(0.3).cgColor; root.addSublayer(l) }
        across.bounds.size = CGSize(width: screen.width * 2, height: 1); down.bounds.size = CGSize(width: 1, height: screen.height * 2)
        // Both are hollow, so what is about to be clicked stays in view.
        let far = [picture(CGSize(width: 640, height: 640), glow: Pen.blue) { p in p.ticks(120, 306, 7, 1.2, Pen.cyan, long: 10); for i in 0..<4 { p.arc(312, Double(i) * 90 + 12, 40, 3, Pen.cyan) } },
                   picture(CGSize(width: 640, height: 640), glow: Pen.red) { p in for i in 0..<3 { p.arc(284, Double(i) * 120, 34, 6, Pen.red) }; p.arc(276, 0, 360, 0.6, Pen.red.withAlphaComponent(0.5)) }]
        let close = [picture(CGSize(width: 190, height: 190), glow: Pen.blue) { p in for i in 0..<3 { p.arc(78, Double(i) * 120, 80, 3, Pen.cyan) }; p.ticks(48, 70, 5, 1.2, Pen.cyan) },
                     picture(CGSize(width: 190, height: 190), glow: Pen.red) { p in for i in 0..<4 { p.arc(54, Double(i) * 90, 36, 4, Pen.red) }; p.arc(46, 0, 360, 0.7, Pen.pink) }]
        for (parent, rings, secs) in [(zone, far, 24.0), (sight, close, 5.0)] {
            for (l, way) in zip(rings, [1.0, -1.7]) { parent.addSublayer(l); forever(l, "transform.rotation.z", 0, way > 0 ? 2 * .pi : -2 * .pi, secs / abs(way)) }
            root.addSublayer(parent); parent.opacity = 0
        }
        sight.addSublayer(text(spot, CGRect(x: 92, y: -44, width: 190, height: 40)))
        shock.addSublayer(picture(CGSize(width: 190, height: 190), glow: Pen.blue) { $0.arc(80, 0, 360, 4, .white); $0.ticks(36, 94, 9, 2, Pen.cyan) }); shock.opacity = 0; root.addSublayer(shock)
        _ = text(shout, CGRect(x: 0, y: 0, width: 420, height: 24), .center); shout.opacity = 0; root.addSublayer(shout)
        for t in tags { root.addSublayer(text(t, CGRect(x: 0, y: 0, width: 230, height: 46))) }
    }

    // MARK: on and off

    func engage(_ want: Bool) {
        guard want != on else { return }
        on = want
        if want { noise.start(); say("Welcome to LARP mode. All unnecessary systems are online.", urgent: true, after: 1.5); if stage.superlayer == nil { build() }; root.removeAllAnimations(); root.opacity = 1; root.isHidden = false; lines = []; boot(); run(true); return }
        noise.stop(); noise.say("LARP mode disengaged. You are a normal person again.", urgent: true, after: 0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [self] in if !on { noise.off() } }
        run(false); once(root, "opacity", [1, 0], 0.3); root.opacity = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in if !on { quietly { root.isHidden = true } } }
    }
    func hush() { if on { noise.hush() } }
    /// The numbers only change while someone can see them.
    func run(_ go: Bool) {
        clock?.invalidate(); clock = nil
        if !go, on { noise.off() }
        if go, on { clock = .scheduledTimer(withTimeInterval: 0.2, repeats: true) { [unowned self] _ in beat() }; beat() }
    }
    private func boot() {
        for (i, w) in widgets.enumerated() where !calm {
            once(w.layer, "opacity", [0, 1, 0.3, 1], 0.6, after: 0.7 + Double(i) * 0.14); once(w.layer, "transform.scale", [1.35, 1], 0.6, after: 0.7 + Double(i) * 0.14)
        }
        let show = CALayer(); show.position = CGPoint(x: screen.width / 2, y: screen.height / 2); root.addSublayer(show)
        let big = dial(300, Pen.cyan, Pen.red, "INITIALIZING UNNECESSARY SYSTEMS // RETICULATING THOUGHT LEADERSHIP // BYPASSING COMMON SENSE // "); show.addSublayer(big)
        if !calm { once(big, "transform.scale", [0.1, 1, 1.08, 3.2], 2.2) }
        func words(_ s: String, _ y: Double, _ font: NSFont, _ color: NSColor) -> CALayer { let l = picture(CGSize(width: 1100, height: 150), glow: color) { _ in
            let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color]); a.draw(at: CGPoint(x: -a.size().width / 2, y: -a.size().height / 2)) }; l.position.y = y; show.addSublayer(l); return l }
        for (color, way) in [(Pen.red, -1.0), (Pen.blue, 1.0), (.white, 0)] {   // colours that do not quite line up
            let l = words("LARP MODE", 0, Self.wide(92, .black), color); if way != 0, !calm { once(l, "position.x", [90 * way, 5 * way, 16 * way, 4 * way, 4 * way, 60 * way], 2.2) }
        }
        _ = words("ENGAGING ALL UNNECESSARY SYSTEMS", 76, Self.wide(17), Pen.cyan)
        show.opacity = 0; once(show, "opacity", [0, 1, 1, 1, 0], 2.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { show.removeFromSuperlayer() }
    }

    // MARK: the lady

    private static let remarks: [String: [String]] = [
        "Position": ["Palm detected.", "Open palm detected. Very powerful.", "Hand located. It is attached to a human."],
        "Pointer": ["Index finger online.", "Pointing detected. Bold strategy.", "Laser finger armed."],
        "Aim": ["Target zone acquired.", "Zone locked. Try to look cool."], "Locked": ["Target zone locked."],
        "Drawing": ["Gesture capture in progress."], "Scrolling": ["Scrolling. Brace yourself.", "Initiating doom scroll."],
        "Desktops": ["Shifting dimensions."], "Two palms": ["Two palms detected. Now we are cooking."], "Windows": ["Deploying every window you forgot about."],
        "Asleep": ["Hands lost. I will wait in the void.", "No hands detected. Are you okay?"], "Paused": ["Manual override. How primitive.", "Keyboard detected. Embarrassing."],
        "Voice": ["Opening communication channel."], "Access needed": ["Access denied. Please check your settings."],
    ]
    private func say(_ s: String, urgent: Bool = false, after: Double = 0) {
        guard on, noise.say(s, urgent: urgent, after: after) else { return }
        lines.append(("LADY: " + s.uppercased(), true)); print()
        quietly { caption.string = NSAttributedString(string: "◖ " + s.uppercased() + " ◗", attributes: [.font: Self.wide(14, .heavy), .foregroundColor: NSColor.white, .backgroundColor: Self.night]) }
    }
    /// The real status panel, read out. Its own words are spoken when something happened, and a remark is made when the hands do something new.
    func status(_ heading: String, _ words: String) {
        guard on else { return }
        let name = heading.components(separatedBy: "   ")[0], first = words.components(separatedBy: "\n👎")[0]
        log(first.replacingOccurrences(of: "\n", with: " ").uppercased())
        mood = name
        if ["LARPdive", "Doing it"].contains(name), !first.hasPrefix("LARP mode") {
            let plain = String(first.filter { $0.isLetter || $0.isNumber || $0.isWhitespace || ".,'’“”!?:-&".contains($0) }.prefix(120))
            if plain.contains(where: \.isLetter) { say(plain, urgent: name == "LARPdive") }
        }
    }
    /// A remark about what the hands are doing now, as soon as she is done with the last one.
    private func remark() {
        guard mood != remarked, !noise.speaking else { return }
        remarked = mood; let now = CACurrentMediaTime()
        if let options = Self.remarks[mood], now - (said[mood] ?? 0) > 7 { said[mood] = now; say(options.randomElement()!) }
    }
    func ask(_ lines: [String]?, simple: Bool) {
        guard on, lines ?? [] != asked else { return }
        asked = lines ?? []
        guard let lines else { return }
        noise.warn(); say((simple ? "" : "Would you like to confirm? ") + lines.joined(separator: ". Then, ") + (simple ? ". Thumb down to abort." : "."), urgent: true, after: 0.4)
    }

    // MARK: every fifth of a second

    private static let junk = ["bypassing firewall … bypassed", "npm install jarvis --force", "downloading more RAM ▓▓▓▓▓▓▓░ 88%", "spawning 47 sub-agents to rename a file", "agent_12 is reviewing agent_11", "agent_11 is reviewing agent_12",
        "hallucination cache warmed", "rm -rf ./doubts", "tokens burned: yes", "git push --force (feelings)", "compiling vibes … 0 errors, 0 features", "decrypting README.md", "synergy handshake OK (200)", "wrapper detected inside wrapper",
        "uploading brain to edge … 3 bars", "rotating the globe (important)", "triangulating your LinkedIn", "fine-tuning on own tweets", "MCP server for the MCP server: up", "enhance … enhance … enhanced", "blockchain: still here for some reason", "enhancing the enhancer"]
    func log(_ s: String) {
        guard on, !s.isEmpty, lines.last(where: { $0.1 })?.0 != s else { return }
        lines.append((s, true)); print()
    }
    private func print() {
        lines = Array(lines.suffix(15))
        let all = NSMutableAttributedString()
        for (s, real) in lines { all.append(NSAttributedString(string: (real ? "▶ " : "  ") + s.prefix(46) + "\n", attributes: [.font: Self.mono(11.5, real ? .bold : .regular), .foregroundColor: real ? NSColor.white : Pen.cyan.withAlphaComponent(0.75)])) }
        quietly { terminal.string = all }
    }
    private func quietly(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }
    private func rows(_ r: [(String, String, NSColor)], _ size: CGFloat, _ align: NSTextAlignment) -> NSAttributedString {
        let all = NSMutableAttributedString()
        for (name, value, color) in r {
            all.append(NSAttributedString(string: name + "\n", attributes: [.font: Self.wide(8.5), .foregroundColor: color.withAlphaComponent(0.8)]))
            all.append(NSAttributedString(string: value + "\n", attributes: [.font: Self.mono(size, .bold), .foregroundColor: color == Pen.red ? Pen.pink : NSColor.white]))
        }
        return all
    }
    /// New numbers, once a second. All of these are real.
    private func show(_ v: Vitals.Now) {
        guard on else { return }
        vital = v
        graphs[0].add(v.cpu, String(format: "%.0f%%", v.cpu * 100)); graphs[1].add(v.gpu, String(format: "%.0f%%", v.gpu * 100)); graphs[2].add(v.ram, String(format: "%.0f/%.0f GB", v.ramUsed, v.ramAll))
        graphs[3].add(v.down, Vitals.speed(v.down)); graphs[4].add(v.up, Vitals.speed(v.up)); graphs[5].add(v.load, String(format: "%.2f", v.load))
        for (b, share) in zip(bars, v.cores) { CATransaction.begin(); CATransaction.setAnimationDuration(0.9); b.transform = CATransform3DMakeScale(1, max(0.03, share), 1); CATransaction.commit() }
        facts = [String(format: "load average: %.2f", v.load), String(format: "disk: %.0f GB free", v.disk), "\(v.programs) processes under my command", "down \(Vitals.speed(v.down)) / up \(Vitals.speed(v.up))",
                 String(format: "memory: %.1f of %.0f GB in use", v.ramUsed, v.ramAll)] + v.hogs.prefix(3).map { String(format: "%@ is eating %.0f%% of a core", $0.name, $0.share * 100) }
        quietly {
            func share(_ x: Double) -> String { String(format: "%.0f%%", x * 100) }
            stats.string = rows([("CPU", share(v.cpu), Pen.cyan), ("GPU", share(v.gpu), Pen.cyan), ("MEMORY", share(v.ram), Pen.cyan), ("USEFULNESS", "2%", Pen.red)], 20, .left)
            threat.string = rows([v.battery.map { ("ARC REACTOR", share($0), Pen.red) } ?? ("ARC REACTOR", "MAINS", Pen.red), ("PROCESSES", "\(v.programs)", Pen.red), ("REVENUE", "$0.00", Pen.red)], 18, .right)
            let all = NSMutableAttributedString()
            for h in v.hogs { all.append(NSAttributedString(string: String(format: "%4.0f%%  ", h.share * 100) + h.name.prefix(20) + "\n", attributes: [.font: Self.mono(12, .bold), .foregroundColor: all.length == 0 ? Pen.pink : NSColor.white])) }
            eaters.string = all
        }
    }
    /// Graphs come and go beside the middle, where the confirmation card goes. One that is in the way of the hand leaves at once.
    private func pop() {
        let now = CACurrentMediaTime(), all = graphs + [hogs], W = stage.bounds.width
        func near(_ f: CGRect) -> Bool { pointers.contains { f.insetBy(dx: -40, dy: -40).contains($0) } }
        for g in all { if let f = g.frame, now > g.until || near(f) { g.frame = nil; quietly { g.layer.opacity = 0 }; once(g.layer, "opacity", [1, 0.2, 0.7, 0], 0.3) } }
        guard tick > 14, tick % 6 == 0, all.filter({ $0.frame != nil }).count < 2, let g = all.filter({ $0.frame == nil && now > $0.until + 1 }).randomElement() else { return }
        let slots: [CGRect] = [306, W - 574].flatMap { (x: Double) -> [CGRect] in (0..<3).map { CGRect(origin: CGPoint(x: x, y: area.minY + 118 + Double($0) * 142), size: Graph.size) } }
        guard let f = slots.filter({ s in !near(s) && !all.contains { $0.frame == s } }).randomElement() else { return }
        g.frame = f; g.until = now + .random(in: 5...9); quietly { g.layer.position = CGPoint(x: f.midX, y: f.midY); g.layer.opacity = 1 }
        once(g.layer, "opacity", [0, 1, 0.2, 1], 0.35); if !calm { once(g.layer, "transform.scale", [0.3, 1.08, 1], 0.35) }
    }
    /// The hand and the mouse, in stage points.
    private var pointers: [CGPoint] {
        let m = NSEvent.mouseLocation
        return [cursor, CGPoint(x: m.x, y: screen.height - m.y)].compactMap { $0.map { CGPoint(x: $0.x / k, y: $0.y / k) } }
    }
    private func beat() {
        tick += 1
        if tick % 3 == 0 { lines.append(((tick % 2 == 0 ? facts : Self.junk).randomElement() ?? "…", false)); print() }
        if tick % 5 == 1 { vitals.measure { [weak self] in self?.show($0) } }
        pop(); remark()
        if noise.micLive() { noise.hush() } else if tick % 9 == 0, !noise.speaking { noise.chirp() }
        quietly {
            caption.isHidden = !noise.speaking
            let day = Date().formatted(.dateTime.weekday(.abbreviated).day(.twoDigits).month(.abbreviated).year()).uppercased(), up = Int(vital.uptime)
            swarm.string = rows([("\(day) // UP \(up / 86400)D \(up / 3600 % 24)H \(up / 60 % 60)M", Self.time.string(from: Date()) + String(format: ".%d", tick % 5 * 2), Pen.cyan)], 26, .center)
            // Whatever is near the hand or the mouse gets out of the way.
            for w in widgets {
                let hit = pointers.contains { w.frame.insetBy(dx: -30, dy: -30).contains($0) }, want: Float = hit ? 0.08 : 0.92
                if w.layer.opacity != want { let was = w.layer.presentation()?.opacity ?? 1; w.layer.opacity = want; once(w.layer, "opacity", [Double(was), Double(want)], 0.18) }
            }
        }
    }

    // MARK: every camera picture

    private func glide(_ l: CALayer, to p: CGPoint) {
        CATransaction.begin(); CATransaction.setDisableActions(cursor == nil || calm); CATransaction.setAnimationDuration(1.0 / 25)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear)); l.position = p; CATransaction.commit()
    }
    func track(_ center: CGPoint?, radius: Double, aim: CGPoint?, dot: Bool) {
        guard on else { return }
        let p = aim ?? center
        zone.opacity = center == nil || dot ? 0 : 0.6; sight.opacity = p == nil ? 0 : 1
        across.isHidden = p == nil; down.isHidden = p == nil
        if let center, let p {
            glide(zone, to: center); glide(sight, to: p); glide(across, to: CGPoint(x: screen.width / 2, y: p.y)); glide(down, to: CGPoint(x: p.x, y: screen.height / 2))
            zone.setAffineTransform(CGAffineTransform(scaleX: radius / 270, y: radius / 270))
            spot.string = NSAttributedString(string: String(format: "X%04.0f Y%04.0f\nLOCK %.1f%%", p.x, p.y, Double.random(in: 97...99.9)), attributes: [.font: Self.mono(12, .bold), .foregroundColor: Pen.pink, .backgroundColor: Self.night])
        }
        if let p, CACurrentMediaTime() - beeped > 0.07, hypot(p.x - beepedAt.x, p.y - beepedAt.y) > 40 { beepedAt = p; beeped = CACurrentMediaTime(); noise.step(1 - p.y / screen.height) }
        if aim != nil, !aiming { noise.hello() }
        cursor = p; aiming = aim != nil; pointing = dot
    }
    /// Every hand as a wire hologram, life size, with the hand that steers on the cursor.
    func hands(_ all: [Hand], steering: Hand?, _ place: (P) -> CGPoint) {
        guard on else { return }
        let bone = CGMutablePath(), dots = CGMutablePath(), net = CGMutablePath(), ray = CGMutablePath(), size = screen.height * 0.95
        if all.count > seen { noise.hello() }; seen = all.count
        for (i, tag) in tags.enumerated() { tag.isHidden = i >= all.count }
        for (i, h) in all.prefix(2).enumerated() {
            guard h.pts.count == 21, h.conf.count == 21 else { tags[i].isHidden = true; continue }
            let f = Features(h), palm = f?.center ?? h.pts[9], finger = f?.pointing == true
            let from = finger ? h.pts[8] : palm, to = !pointing && steering?.pts == h.pts ? cursor ?? place(palm) : place(from)
            func at(_ p: P) -> CGPoint { CGPoint(x: to.x + (p.x - from.x) * size, y: to.y + (p.y - from.y) * size) }
            for chain in [[0, 1, 2, 3, 4], [0, 5, 6, 7, 8], [9, 10, 11, 12], [13, 14, 15, 16], [0, 17, 18, 19, 20], [5, 9, 13, 17]] {
                let good = chain.filter { h.conf[$0] > 0.2 }; if good.count > 1 { bone.addLines(between: good.map { at(h.pts[$0]) }) }
            }
            for j in h.pts.indices where h.conf[j] > 0.2 && !(finger && j == 8) {   // the fingertip is on the target, so nothing is drawn there
                let r = [4, 8, 12, 16, 20].contains(j) ? 9.0 : 3.5, c = at(h.pts[j]); dots.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            let tips = [0, 4, 8, 12, 16, 20].filter { h.conf[$0] > 0.2 }.map { at(h.pts[$0]) }; if tips.count > 2 { net.addLines(between: tips); net.closeSubpath() }
            let wrist = at(h.pts[0]), left = wrist.x < screen.width / 2, end = CGPoint(x: left ? 290 * k : screen.width - 230 * k, y: (area.minY + (left ? 290 : 545)) * k)
            ray.addLines(between: [end, CGPoint(x: (end.x + wrist.x) / 2, y: end.y), wrist])
            tags[i].position = CGPoint(x: min(screen.width - 120, wrist.x + 140), y: min(screen.height - 30, wrist.y + 20))
            tags[i].string = NSAttributedString(string: "HAND_0\(i + 1) // HUMAN (PROBABLY)\n" + (f.map { String(format: "OPEN %.2f  PINCH %.2f", $0.openness, min(9, $0.pinch)) } ?? "SIGNAL WEAK"), attributes: [.font: Self.mono(11, .bold), .foregroundColor: Pen.cyan, .backgroundColor: Self.night])
        }
        for (l, p) in [(bones, bone), (glow, bone), (joints, dots), (web, net), (beam, ray)] { l.path = p; l.opacity = cursor == nil ? 0.35 : !aiming ? 1 : l === glow ? 0.12 : 0.6 }   // faint while aiming, or it hides the buttons
    }
    func strike(_ p: CGPoint, warning: Bool) {
        guard on else { return }
        let s = warning ? "ARE YOU SURE, COMMANDER?" : ["CLICK DEPLOYED", "DIRECT HIT", "BUTTON NEUTRALIZED", "MAINFRAME ACCESSED", "SYNERGY ACHIEVED", "ENHANCE"].randomElement()!
        shock.position = p; shout.position = CGPoint(x: min(screen.width - 210, max(210, p.x)), y: max(60, p.y - 96))
        shout.string = NSAttributedString(string: s, attributes: [.font: Self.wide(16, .black), .foregroundColor: warning ? Pen.red : NSColor.white, .backgroundColor: Self.night])
        if !calm { once(shock, "transform.scale", [0.2, 2.6], 0.5); once(shout, "position.y", [shout.position.y + 24, shout.position.y], 0.25) }
        once(shock, "opacity", [1, 0], 0.5); once(shout, "opacity", [1, 1, 0], 1)
        log("\(s) @ \(Int(p.x)),\(Int(p.y))"); if warning { noise.warn() } else { noise.click() }
        say(s.capitalized + ".", urgent: warning)
    }
}
