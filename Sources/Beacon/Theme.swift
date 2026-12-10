import AppKit
import BeaconCore

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var cgColor: CGColor { nsColor.cgColor }
}

/// Fonts, colors and metrics derived from the config, measured once per config.
struct Theme {
    let config: Config.Appearance
    let font: NSFont
    let searchFont: NSFont
    let footerFont: NSFont
    let lineHeight: CGFloat
    let searchLineHeight: CGFloat
    let searchBarHeight: CGFloat
    let footerHeight: CGFloat
    let iconSize: CGFloat
    let visibleRows: Int
    static let errorColor = NSColor(srgbRed: 0.90, green: 0.49, blue: 0.50, alpha: 1)

    init(_ a: Config.Appearance) {
        config = a
        let size = CGFloat(a.fontSize)
        func make(_ s: CGFloat) -> NSFont {
            (a.font.isEmpty ? nil : NSFont(name: a.font, size: s)) ?? NSFont.systemFont(ofSize: s)
        }
        font = make(size)
        searchFont = make(round(size * 1.25))
        footerFont = make(round(size * 0.875))
        lineHeight = Theme.lineHeight(font)
        searchLineHeight = Theme.lineHeight(searchFont)
        let pad = CGFloat(a.padding)
        searchBarHeight = round(searchLineHeight + pad * 3)
        footerHeight = a.footer ? round(CGFloat(a.rowHeight) + pad) : 0
        iconSize = round(CGFloat(a.rowHeight) * 0.75)
        let list = CGFloat(a.height) - searchBarHeight - footerHeight - pad
        visibleRows = max(1, Int(list / CGFloat(a.rowHeight)))
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(NSLayoutManager().defaultLineHeight(for: font))
    }

    func width(of text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}
