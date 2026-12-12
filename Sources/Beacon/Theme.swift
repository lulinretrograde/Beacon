import AppKit
import BeaconCore

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var cgColor: CGColor { nsColor.cgColor }
}

/// Fonts, colors and metrics derived from the config, measured once per config.
struct Theme {
    let config: Config.Appearance
    let titleFont: NSFont
    let textFont: NSFont
    /// Inner margin of windows.
    let padding: CGFloat
    let titleBarHeight: CGFloat
    let buttonBarHeight: CGFloat

    init(_ a: Config.Appearance) {
        config = a
        let size = CGFloat(a.fontSize)
        func make(_ s: CGFloat) -> NSFont {
            (a.font.isEmpty ? nil : NSFont(name: a.font, size: s)) ?? NSFont.systemFont(ofSize: s)
        }
        titleFont = make(round(size * 1.25))
        textFont = make(round(size * 0.875))
        padding = round(size / 2)
        titleBarHeight = round(Theme.lineHeight(titleFont) + padding * 3)
        buttonBarHeight = round(size * 2.125 + padding)
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(NSLayoutManager().defaultLineHeight(for: font))
    }

    func width(of text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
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
