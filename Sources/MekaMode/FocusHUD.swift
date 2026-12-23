import AppKit
import MekaCore

/// All coordinates are in screen points, with the origin at the top left.
final class FocusHUD {
    static let amber = NSColor(srgbRed: 1, green: 0.72, blue: 0.29, alpha: 1)
    static let mint = NSColor(srgbRed: 0.38, green: 1, blue: 0.81, alpha: 1)
    static let warning = NSColor(srgbRed: 1, green: 0.34, blue: 0.32, alpha: 1)
    private let graphite = NSColor(white: 0.04, alpha: 0.8).cgColor
    private let zone = CALayer(), cursor = CALayer(), impact = CALayer()
    private let marks = CAShapeLayer(), edge = CAShapeLayer()
    private let corners = CAShapeLayer(), backing = CAShapeLayer(), point = CAShapeLayer(), progress = CAShapeLayer()
    private let near = CAShapeLayer(), pick = CAShapeLayer(), border = CAShapeLayer()
    private let ripple = CAShapeLayer(), hit = CAShapeLayer(), confirmationBorder = CAShapeLayer()
    private var lastRadius = 0.0, pointRadius = 0.0, lastTargets: [Target] = [], lastPick: Target?
    private var locked = false, stylus = false
    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(on canvas: CALayer) {
        func stroke(_ l: CAShapeLayer, _ width: CGFloat, _ color: CGColor, on parent: CALayer) {
            l.fillColor = nil; l.lineCap = .round; l.lineJoin = .round
            l.lineWidth = width; l.strokeColor = color
            parent.addSublayer(l)
        }
        stroke(near, 1, NSColor.secondaryLabelColor.cgColor, on: canvas)
        stroke(border, 3.5, graphite, on: canvas)
        stroke(pick, 2, Self.mint.cgColor, on: canvas)
        canvas.addSublayer(zone)
        stroke(edge, 3.5, graphite, on: zone)
        stroke(marks, 1.8, Self.amber.cgColor, on: zone)
        canvas.addSublayer(cursor)
        stroke(backing, 4, graphite, on: cursor)
        stroke(corners, 2, .white, on: cursor)
        stroke(point, 1.4, graphite, on: cursor)
        stroke(progress, 2.5, Self.amber.cgColor, on: cursor)
        let arc = CGMutablePath()
        arc.addArc(center: .zero, radius: 19, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        progress.path = arc
        canvas.addSublayer(impact)
        stroke(confirmationBorder, 2, Self.warning.cgColor, on: impact)
        stroke(ripple, 1.5, Self.mint.cgColor, on: impact)
        stroke(hit, 2.5, .white, on: impact)
        ripple.path = disc(16)
        for layer in [cursor, impact] {
            layer.shadowOpacity = 0.55; layer.shadowOffset = CGSize(width: 0, height: 1); layer.shadowRadius = 2
        }
        let brackets = CGMutablePath()
        for x in [-1.0, 1.0] {
            for y in [-1.0, 1.0] {
                brackets.move(to: CGPoint(x: 5 * x, y: 11 * y))
                brackets.addArc(tangent1End: CGPoint(x: 11 * x, y: 11 * y),
                                tangent2End: CGPoint(x: 11 * x, y: 5 * y), radius: 4)
                brackets.addLine(to: CGPoint(x: 11 * x, y: 5 * y))
            }
        }
        corners.path = brackets; backing.path = brackets; hit.path = brackets
        cursor.opacity = 0; zone.opacity = 0; impact.opacity = 0
    }

    private func disc(_ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r), transform: nil)
    }

    /// Leave the interior clear. The four arcs and diagonal ticks sit on the actual selection radius.
    private func boundary(_ r: CGFloat) -> CGPath {
        let p = CGMutablePath(), span = min(0.23, 32 / r)
        for i in 0..<4 {
            let a = CGFloat(i) * .pi / 2
            p.move(to: CGPoint(x: r * cos(a - span), y: r * sin(a - span)))
            p.addArc(center: .zero, radius: r, startAngle: a - span, endAngle: a + span, clockwise: false)
            let d = a + .pi / 4
            p.move(to: CGPoint(x: (r - 5) * cos(d), y: (r - 5) * sin(d)))
            p.addLine(to: CGPoint(x: r * cos(d), y: r * sin(d)))
        }
        return p
    }

    private func animate(_ layer: CALayer, _ key: String, from: CGFloat, to: CGFloat, duration: Double) {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from; a.toValue = to; a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(a, forKey: key)
    }

    private func place(_ layer: CALayer, at p: CGPoint?, opacity: Float = 1) {
        let alpha: Float = p == nil ? 0 : opacity
        if let p, p != layer.position {
            // Interpolate only consecutive samples. Never fly across the screen on acquisition.
            CATransaction.begin()
            CATransaction.setDisableActions(layer.opacity == 0 || reduced)
            CATransaction.setAnimationDuration(1.0 / 25)   // a little longer than a picture lasts, or it stands still before the next one
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
            layer.position = p
            CATransaction.commit()
        }
        if layer.opacity != alpha {
            animate(layer, "opacity", from: CGFloat(layer.presentation()?.opacity ?? layer.opacity), to: CGFloat(alpha), duration: 0.1)
            layer.opacity = alpha
        }
    }

    func update(center: CGPoint?, radius r: Double, aim: CGPoint?, dot: Bool, recording: Bool,
                hold: Double, targets: [Target], selected: Target?) {
        let fixed = aim != nil
        let base = fixed || dot ? Self.mint : Self.amber
        let accent = recording || selected?.risky == true ? Self.warning : base
        place(zone, at: dot ? nil : center, opacity: fixed ? 0.95 : 0.68)
        if center != nil, !dot, lastRadius != r {
            lastRadius = r
            marks.path = boundary(r); edge.path = marks.path
        }
        place(cursor, at: aim ?? center)
        if center != nil {
            marks.strokeColor = base.cgColor
            if fixed && !locked && !reduced {
                animate(cursor, "transform.scale", from: 1.45, to: 1, duration: 0.16)
            }
            let snapped = selected != nil && !dot
            let size = dot ? r : snapped ? 1.6 : 2.6
            if size != pointRadius {
                pointRadius = size
                point.path = disc(size)
            }
            // The target outline carries the highlight. Leave its label legible.
            backing.opacity = snapped ? 0.4 : 1
            corners.opacity = snapped ? 0.65 : 1
            backing.isHidden = dot; corners.isHidden = dot
            corners.strokeColor = (fixed && !snapped ? NSColor.white : accent).cgColor
            point.fillColor = accent.cgColor
            progress.strokeColor = accent.cgColor
            progress.strokeEnd = hold
        }
        progress.isHidden = hold == 0 || center == nil
        if targets != lastTargets || selected != lastPick || fixed != locked || dot != stylus {
            near.path = Overlay.outline(targets.filter { $0 != selected }.map(\.rect))
            near.strokeColor = base.withAlphaComponent(0.32).cgColor
            pick.path = selected.map { Overlay.outline([$0.rect]) }
            border.path = pick.path
            pick.strokeColor = accent.cgColor
            pick.fillColor = accent.withAlphaComponent(0.075).cgColor
            lastPick = selected; lastTargets = targets
        }
        locked = fixed; stylus = dot
    }

    /// Independent of camera frames so a second click can land before the first pulse has faded.
    func flash(at p: CGPoint, confirmation: CGRect?) {
        impact.position = p
        confirmationBorder.path = confirmation.map { Overlay.outline([$0.offsetBy(dx: -p.x, dy: -p.y)]) }
        let color = confirmation != nil ? Self.warning : Self.mint
        hit.strokeColor = color.cgColor; ripple.strokeColor = color.cgColor
        ripple.isHidden = reduced || confirmation != nil
        let scale = reduced ? 1.0 : 0.55
        hit.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        if !reduced {
            animate(hit, "transform.scale", from: 1.25, to: 0.55, duration: 0.17)
            animate(ripple, "transform.scale", from: 0.4, to: 1.9, duration: 0.3)
        }
        animate(impact, "opacity", from: 1, to: 0, duration: confirmation != nil ? 0.48 : 0.3)
    }
}
