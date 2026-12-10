import AppKit
import BeaconCore

/// A short message from dictation in the launcher's style, next to the mouse pointer or at the bottom of
/// the screen. It never takes focus or clicks.
@MainActor
final class DictationHUD {
    enum Place { case pointer, screenBottom }

    private let window: NSPanel
    private var message: HUDMessage?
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
    }

    func show(_ text: String, isError: Bool = false, at place: Place, config: Config, hideAfter: TimeInterval? = nil) {
        hideTimer?.invalidate()
        hideTimer = nil
        let look = DialogLook(config, isError: isError)
        if window.isVisible, let message, message.look.isError == look.isError, message.look.theme.config == look.theme.config {
            message.text = text
        } else {
            let new = HUDMessage(text, look: look)
            message = new
            window.contentView = new
        }
        guard let message else { return }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let size = message.size(maxWidth: area.width - 20)
            var origin = NSPoint(x: area.midX - size.width / 2, y: area.minY + 40)
            if place == .pointer {
                origin.x = min(max(mouse.x - size.width / 2, area.minX + 10), area.maxX - size.width - 10)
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
        window.contentView = nil
        message = nil
    }
}

/// One line of text on the launcher's background.
final class HUDMessage: NSView {
    let look: DialogLook
    private let plate: DialogPlate
    private let label = NSTextField(labelWithString: "")
    private static let padX: CGFloat = 14, padY: CGFloat = 9

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; needsLayout = true }
    }

    init(_ text: String, look: DialogLook) {
        self.look = look
        plate = DialogPlate(look, cornerRadius: min(10, CGFloat(look.theme.config.cornerRadius)))
        super.init(frame: .zero)
        label.font = look.theme.footerFont
        label.textColor = look.titleColor
        label.lineBreakMode = .byTruncatingTail
        for view in [plate, label] { addSubview(view) }
        self.text = text
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func size(maxWidth: CGFloat) -> NSSize {
        let text = label.intrinsicContentSize
        return NSSize(width: min(maxWidth, ceil(text.width) + 4 + Self.padX * 2), height: ceil(text.height) + Self.padY * 2)
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        label.frame = bounds.insetBy(dx: Self.padX, dy: Self.padY)
    }
}
