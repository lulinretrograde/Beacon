import AppKit
import BeaconCore

/// A small pill with a message from dictation, next to the mouse pointer or at the bottom of the screen.
/// It never takes focus or clicks.
@MainActor
final class DictationHUD {
    enum Place { case pointer, screenBottom }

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

    func show(_ text: String, isError: Bool = false, at place: Place, appearance: Config.Appearance, hideAfter: TimeInterval? = nil) {
        hideTimer?.invalidate()
        hideTimer = nil
        view.theme = Theme(appearance)
        view.text = text
        view.isError = isError

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let size = view.fittingSize(maxWidth: area.width - 40)
            var origin = NSPoint(x: area.midX - size.width / 2, y: area.minY + 40)
            if place == .pointer {
                origin.x = min(max(mouse.x - size.width / 2, area.minX + 20), area.maxX - size.width - 20)
                origin.y = mouse.y - size.height - 28
                if origin.y < area.minY + 8 { origin.y = mouse.y + 28 }
            }
            window.setFrame(NSRect(x: round(origin.x), y: round(origin.y), width: size.width, height: size.height), display: true)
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

    override var isFlipped: Bool { true }

    func fittingSize(maxWidth: CGFloat) -> NSSize {
        guard let theme else { return .zero }
        let height = round(Theme.lineHeight(theme.footerFont) * 2)
        return NSSize(width: min(maxWidth, theme.width(of: text, theme.footerFont) + height + 2), height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let theme else { return }
        let a = theme.config
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        a.background.nsColor.setFill()
        pill.fill()
        a.border.nsColor.setStroke()
        pill.stroke()

        let x = bounds.height / 2
        let lineH = Theme.lineHeight(theme.footerFont)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(
            in: NSRect(x: x, y: floor((bounds.height - lineH) / 2), width: max(0, bounds.width - x - bounds.height / 2 + 2), height: lineH),
            withAttributes: [.font: theme.footerFont, .paragraphStyle: style,
                             .foregroundColor: isError ? Theme.errorColor : a.foreground.nsColor])
    }
}
