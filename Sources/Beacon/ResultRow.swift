import AppKit

/// What one row shows.
struct RowModel: Equatable {
    var title: String
    /// Dimmed, after the title.
    var detail: String?
    var kind: String
    /// The kind is drawn in the accent color, e.g. for running apps.
    var highlighted: Bool
    var icon: CGImage?

    static func == (a: RowModel, b: RowModel) -> Bool {
        a.title == b.title && a.detail == b.detail && a.kind == b.kind && a.highlighted == b.highlighted && a.icon === b.icon
    }
}

/// One result: icon, name, and a right-aligned kind label. Built from layers so changing
/// a row's content or selection is cheap and needs no drawRect.
final class ResultRow: NSView {
    private let iconLayer = CALayer()
    private let titleLayer = CATextLayer()
    private let kindLayer = CATextLayer()
    private var model: RowModel?
    private var isSelected = false
    private var theme: Theme?
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        iconLayer.contentsGravity = .resizeAspect
        for t in [titleLayer, kindLayer] {
            t.truncationMode = .end
            t.isWrapped = false
        }
        kindLayer.alignmentMode = .right
        for l in [iconLayer, titleLayer, kindLayer] {
            l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "string": NSNull(),
                         "foregroundColor": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(l)
        }
        layer?.actions = ["backgroundColor": NSNull()]
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    func apply(_ theme: Theme, kindWidth: CGFloat) {
        self.theme = theme
        let a = theme.config
        let h = bounds.height, w = bounds.width, pad = CGFloat(a.padding)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        layer?.cornerRadius = min(8, CGFloat(a.cornerRadius) - pad / 2)

        let iconX = pad
        iconLayer.frame = NSRect(x: iconX, y: (h - theme.iconSize) / 2, width: theme.iconSize, height: theme.iconSize)
        iconLayer.isHidden = !a.showIcons
        let titleX = a.showIcons ? iconX + theme.iconSize + pad * 1.25 : iconX
        let textY = floor((h - theme.lineHeight) / 2)
        let kindX = w - pad - kindWidth
        titleLayer.frame = NSRect(x: titleX, y: textY, width: max(0, kindX - pad - titleX), height: theme.lineHeight)
        kindLayer.frame = NSRect(x: kindX, y: textY, width: kindWidth, height: theme.lineHeight)
        for t in [titleLayer, kindLayer] {
            t.font = theme.font
            t.fontSize = theme.font.pointSize
            t.contentsScale = scale
        }
        iconLayer.contentsScale = scale
        let m = model
        model = nil
        if let m { show(m, selected: isSelected) }
    }

    func show(_ new: RowModel, selected: Bool) {
        guard let theme else { return }
        if new != model {
            titleLayer.string = new.detail.map { title(new.title, detail: $0, theme) } ?? new.title as Any
            kindLayer.string = new.kind
            iconLayer.contents = new.icon
        }
        if new != model || selected != isSelected {
            titleLayer.foregroundColor = theme.config.foreground.cgColor
            kindLayer.foregroundColor = (new.highlighted ? theme.config.accent : theme.config.dimmed).cgColor
            layer?.backgroundColor = selected ? theme.config.selection.cgColor : nil
        }
        model = new
        isSelected = selected
        isHidden = false
    }

    /// A layer's font and color don't reach an attributed string, so it brings its own.
    private func title(_ title: String, detail: String, _ theme: Theme) -> NSAttributedString {
        let text = NSMutableAttributedString(string: title, attributes: [.font: theme.font, .foregroundColor: theme.config.foreground.cgColor])
        text.append(NSAttributedString(string: "  " + detail, attributes: [.font: theme.font, .foregroundColor: theme.config.dimmed.cgColor]))
        return text
    }

    func clear() {
        model = nil
        isHidden = true
    }
}
