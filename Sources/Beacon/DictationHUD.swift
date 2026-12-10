import AppKit
import BeaconCore

/// A small pill near the bottom of the screen that shows what dictation is doing.
/// It never takes focus or clicks.
@MainActor
final class DictationHUD {
    private let window: NSPanel
    private let view = PillView()
    private var hideTimer: Timer?

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = view
    }

    /// The loudness of the voice, 0...1; nil hides the meter.
    var level: CGFloat? { didSet { view.level = level } }

    func show(_ text: String, isError: Bool = false, level: CGFloat? = nil, appearance: Config.Appearance, hideAfter: TimeInterval? = nil) {
        hideTimer?.invalidate()
        hideTimer = nil
        view.theme = Theme(appearance)
        view.text = text
        view.isError = isError
        self.level = level

        let wasVisible = window.isVisible
        let mouse = NSEvent.mouseLocation
        let screen = (wasVisible ? window.screen : nil)
            ?? NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let size = view.fittingSize(maxWidth: area.width - 40)
            window.setFrame(NSRect(x: round(area.midX - size.width / 2), y: area.minY + 40,
                                   width: size.width, height: size.height), display: true)
        }
        window.orderFrontRegardless()
        window.invalidateShadow()
        if let hideAfter {
            hideTimer = Timer.scheduledTimer(withTimeInterval: hideAfter, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }
        }
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        window.orderOut(nil)
    }
}

private final class PillView: NSView {
    var theme: Theme? { didSet { needsDisplay = true } }
    var text = "" { didSet { needsDisplay = true } }
    var isError = false { didSet { needsDisplay = true } }
    var level: CGFloat? { didSet { needsDisplay = true } }

    private static let barScales: [CGFloat] = [0.5, 0.8, 1, 0.7, 0.45]
    private static let barWidth: CGFloat = 3, barGap: CGFloat = 3
    private var meterWidth: CGFloat { level == nil ? 0 : CGFloat(Self.barScales.count) * (Self.barWidth + Self.barGap) + 8 }

    override var isFlipped: Bool { true }

    func fittingSize(maxWidth: CGFloat) -> NSSize {
        guard let theme else { return .zero }
        let height = round(Theme.lineHeight(theme.footerFont) * 2)
        return NSSize(width: min(maxWidth, theme.width(of: text, theme.footerFont) + meterWidth + height + 2), height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let theme else { return }
        let a = theme.config
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        a.background.nsColor.setFill()
        pill.fill()
        a.border.nsColor.setStroke()
        pill.stroke()

        var x = bounds.height / 2
        if let level {
            a.accent.nsColor.setFill()
            for (i, scale) in Self.barScales.enumerated() {
                let h = max(Self.barWidth, bounds.height * 0.55 * level * scale)
                let bar = NSRect(x: x + CGFloat(i) * (Self.barWidth + Self.barGap), y: bounds.midY - h / 2, width: Self.barWidth, height: h)
                NSBezierPath(roundedRect: bar, xRadius: Self.barWidth / 2, yRadius: Self.barWidth / 2).fill()
            }
            x += meterWidth
        }

        let lineH = Theme.lineHeight(theme.footerFont)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(
            in: NSRect(x: x, y: floor((bounds.height - lineH) / 2), width: max(0, bounds.width - x - bounds.height / 2 + 2), height: lineH),
            withAttributes: [.font: theme.footerFont, .paragraphStyle: style,
                             .foregroundColor: isError ? Theme.errorColor : a.foreground.nsColor])
    }
}
