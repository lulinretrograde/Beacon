import AppKit

/// The bar along the bottom: a message at the left, keyboard hints with keycaps at the right.
final class FooterView: NSView {
    struct Hint: Equatable {
        var label: String
        var keys: [String]
    }

    var theme: Theme? { didSet { needsDisplay = true } }
    var message = "" { didSet { if message != oldValue { needsDisplay = true } } }
    var messageIsError = false { didSet { if messageIsError != oldValue { needsDisplay = true } } }
    var hints: [Hint] = [] { didSet { if hints != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let theme else { return }
        let a = theme.config
        let font = theme.footerFont
        let pad = CGFloat(a.padding) * 2
        let lineH = Theme.lineHeight(font)
        let textY = floor((bounds.height - lineH) / 2)
        let fg = a.foreground.nsColor

        // Hints, laid out from the right edge.
        let capH = round(lineH * 1.25)
        let capY = floor((bounds.height - capH) / 2)
        var x = bounds.width - pad
        for hint in hints.reversed() {
            for key in hint.keys.reversed() {
                let w = max(capH, theme.width(of: key, font) + 10)
                x -= w
                Keycap.draw(key, in: NSRect(x: x, y: capY, width: w, height: capH), font: font,
                            color: fg.withAlphaComponent(0.85))
                x -= 4
            }
            x -= 6
            let w = theme.width(of: hint.label, font)
            x -= w
            (hint.label as NSString).draw(at: NSPoint(x: x, y: textY), withAttributes: [.font: font, .foregroundColor: fg])
            x -= pad
        }

        guard !message.isEmpty else { return }
        let color = messageIsError ? Theme.errorColor : a.dimmed.nsColor
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (message as NSString).draw(in: NSRect(x: pad, y: textY, width: max(0, x - pad), height: lineH),
                                   withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}

enum Keycap {
    /// An outlined rounded key with its glyph centered.
    static func draw(_ glyph: String, in rect: NSRect, font: NSFont, color: NSColor) {
        let box = rect.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: box, xRadius: rect.height * 0.22, yRadius: rect.height * 0.22)
        path.lineWidth = 1
        color.setStroke()
        path.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (glyph as NSString).size(withAttributes: attrs)
        (glyph as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                 withAttributes: attrs)
    }
}
