import AppKit

private func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func adaptive(_ light: Int, _ dark: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(name: nil) { ($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light)).withAlphaComponent(alpha) }
}

enum Ink {
    // One color per owner, the same in every bar and dot.
    static let claude = adaptive(0xC8623F, 0xE08A6A)
    static let models = adaptive(0x6C55D9, 0xA08FF5)
    static let docker = adaptive(0x1F7FC4, 0x56AEEB)
    static let trash = adaptive(0x3F8F98, 0x73C2CA)
    static let other = adaptive(0x8A8A8E, 0x98989D)
    // State
    static let calm = adaptive(0x2B9A66, 0x4CC38A)
    static let busy = adaptive(0xB56F00, 0xF2B23E)
    static let hard = adaptive(0xD13438, 0xFF6B66)
    static let stop = adaptive(0xC9302C, 0xC9302C)
    static let needsYou = adaptive(0xF0B000, 0xFFD02E)
    static let onYellow = adaptive(0x1D1D1F, 0x1D1D1F)
    static let unread = adaptive(0x1A7BFF, 0x4C9DFF)
    // Surfaces and text
    static let track = adaptive(0x000000, 0xFFFFFF, alpha: 0.11)
    static let seam = adaptive(0x000000, 0xFFFFFF, alpha: 0.28)
    static let chip = adaptive(0x000000, 0xFFFFFF, alpha: 0.07)
    static let chipHover = adaptive(0x000000, 0xFFFFFF, alpha: 0.15)
    static let merge = adaptive(0x7440E0, 0x8250EA)       // a pull request waits
    static let exposed = adaptive(0xD13438, 0xFF6B66, alpha: 0.16)
    // The strip of sessions
    static let works = adaptive(0x178A3C, 0x3DDC74)
    static let news = adaptive(0x0A66E0, 0x0A66E0)        // under a white number
    static let soft = adaptive(0x000000, 0xFFFFFF, alpha: 0.66)
    static let wire = adaptive(0x000000, 0xFFFFFF)        // drawn at a third of its strength
    static let knob = adaptive(0xE3E4E8, 0xE3E4E8)
    static let note = adaptive(0x74747A, 0x98989D)
}

/// Text, dots and symbols, shared by the widget and its detail card.
class InkView: NSView {
    /// Off while a layout is only being measured.
    var drawing = false

    override var isFlipped: Bool { true }

    func fill(_ r: NSRect, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
    func dot(at rightEdge: CGFloat, _ top: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: rightEdge - 7, y: top, width: 7, height: 7)).fill()
    }

    private var symbols: [String: NSImage] = [:]
    func icon(_ name: String, _ size: CGFloat, _ color: NSColor, centerX: CGFloat, centerY: CGFloat, weight: NSFont.Weight = .medium) {
        guard drawing else { return }
        let c = (color.usingColorSpace(.sRGB) ?? .gray), key = "\(name)|\(size)|\(weight.rawValue)|\(c.redComponent)|\(c.greenComponent)|\(c.blueComponent)|\(c.alphaComponent)"
        if symbols[key] == nil {
            let look = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [c]))
            symbols[key] = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
        }
        guard let image = symbols[key] else { return }
        image.draw(in: NSRect(x: centerX - image.size.width / 2, y: centerY - image.size.height / 2, width: image.size.width, height: image.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    // MARK: Text

    static func digits(_ size: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .regular) }

    // Shaping Hebrew text is the most expensive thing this app does, so finished lines are kept.
    private var lines: [String: (line: CTLine, width: CGFloat, ascent: CGFloat)] = [:]

    @discardableResult
    func text(_ string: String, _ font: NSFont, _ color: NSColor, right: CGFloat? = nil, left: CGFloat? = nil, y: CGFloat, max: CGFloat) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        let key = "\(font.pointSize)|\(font.fontDescriptor.symbolicTraits.rawValue)|\(font.fontName)|\(Int(max))|\(string)"
        if lines[key] == nil {
            if lines.count > 500 { lines.removeAll() }
            let style = NSMutableParagraphStyle()
            style.baseWritingDirection = .rightToLeft
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: style, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
            var line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
            if CTLineGetTypographicBounds(line, nil, nil, nil) > Double(max) {
                let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
                line = CTLineCreateTruncatedLine(line, Double(max), .end, dots) ?? line
            }
            var ascent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, nil, nil)
            lines[key] = (line, ceil(width), ascent)
        }
        let made = lines[key]!
        if drawing, let context = NSGraphicsContext.current?.cgContext {
            context.setFillColor(color.cgColor)
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            context.textPosition = CGPoint(x: left ?? right! - made.width, y: y + ceil(made.ascent) + 1)
            CTLineDraw(made.line, context)
        }
        return made.width
    }
}
