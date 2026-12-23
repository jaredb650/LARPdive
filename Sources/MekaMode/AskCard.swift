import AppKit

/// What Meka Mode is about to do, with a thumb up or down as the answer. In the middle of the screen, where it cannot be missed.
final class AskCard: CALayer {
    private let words = CATextLayer(), size: CGSize
    private var answers: [(tile: CALayer, fill: CALayer)] = [], shown = ""
    private static let width = 460.0, pad = 22.0, button = 44.0

    init(on screen: CGSize, scale: CGFloat) {
        size = screen
        super.init()
        backgroundColor = NSColor(srgbRed: 0.065, green: 0.08, blue: 0.105, alpha: 0.96).cgColor
        cornerRadius = 22; cornerCurve = .continuous; borderWidth = 1; borderColor = NSColor(white: 1, alpha: 0.16).cgColor
        shadowOpacity = 0.35; shadowRadius = 18; shadowOffset = CGSize(width: 0, height: 6)
        words.isWrapped = true; words.contentsScale = scale; addSublayer(words)
        for (name, color) in [("👍  Do it", FocusHUD.mint), ("👎  Cancel", FocusHUD.warning), ("👎  Thumb down to cancel", FocusHUD.mint)] {
            let tile = CALayer(), fill = CALayer(), label = CATextLayer(), full = Self.width - 2 * Self.pad, w = answers.count == 2 ? full : (full - 12) / 2   // the last one is the loading bar
            tile.bounds.size = CGSize(width: w, height: Self.button)
            tile.backgroundColor = NSColor(white: 1, alpha: 0.08).cgColor; tile.cornerRadius = 12; tile.masksToBounds = true
            fill.backgroundColor = color.withAlphaComponent(0.45).cgColor
            label.string = name; label.font = NSFont.systemFont(ofSize: 15, weight: .semibold); label.fontSize = 15; label.alignmentMode = .center
            label.contentsScale = scale; label.frame = CGRect(x: 0, y: 12, width: w, height: 22)
            tile.addSublayer(fill); tile.addSublayer(label); addSublayer(tile); answers.append((tile, fill))
        }
        isHidden = true
    }
    override init(layer: Any) { size = .zero; super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func show(_ said: String, _ lines: [String], up: Bool?, hold: Double, loading: Double?) {
        let key = said + "\n" + lines.joined(separator: "\n")
        if key != shown {
            shown = key
            func part(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSAttributedString {
                NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            }
            let all = NSMutableAttributedString()
            all.append(part("You said “\(said.prefix(200))”\n", 13, .regular, NSColor(white: 1, alpha: 0.65)))
            all.append(part("\n", 9, .regular, .white))   // a text layer ignores paragraph spacing
            all.append(part((lines.count > 1 ? lines.enumerated().map { "\($0 + 1).  \($1)" } : lines).joined(separator: "\n"), 20, .semibold, .white))
            words.string = all
            let w = Self.width - 2 * Self.pad, h = ceil(all.boundingRect(with: CGSize(width: w, height: 2000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 6
            frame = CGRect(x: (size.width - Self.width) / 2, y: (size.height - h - Self.button - 3 * Self.pad) / 2, width: Self.width, height: h + Self.button + 2.8 * Self.pad)
            shadowPath = CGPath(roundedRect: bounds, cornerWidth: 22, cornerHeight: 22, transform: nil)
            words.frame = CGRect(x: Self.pad, y: Self.pad, width: w, height: h)
            for (i, a) in answers.enumerated() { a.tile.frame.origin = CGPoint(x: Self.pad + Double(i % 2) * (a.tile.bounds.width + 12), y: Self.pad * 1.8 + h) }
        }
        for (a, mine) in zip(answers, [true, false]) { a.fill.frame = CGRect(x: 0, y: 0, width: up == mine ? a.tile.bounds.width * hold : 0, height: Self.button) }
        for (i, a) in answers.enumerated() { a.tile.isHidden = (i == 2) != (loading != nil) }
        if let loading {   // fills up by itself, and turns red while a thumb down is held
            let bar = answers[2], no = up == false
            bar.fill.frame = CGRect(x: 0, y: 0, width: bar.tile.bounds.width * (no ? hold : loading), height: Self.button)
            bar.fill.backgroundColor = (no ? FocusHUD.warning : FocusHUD.mint).withAlphaComponent(0.45).cgColor
        }
        isHidden = false
    }
}
