import AppKit
import BeaconCore

/// A short message from dictation in the spell's style, next to the mouse pointer or at the bottom of
/// the screen. It never takes focus or clicks.
@MainActor
final class DictationHUD {
    enum Place { case pointer, screenBottom }

    private let window: NSPanel
    private var message: SpellMessage?
    private var hideTimer: Timer?

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
    }

    func show(_ text: String, isError: Bool = false, at place: Place, config: Config, hideAfter: TimeInterval? = nil) {
        hideTimer?.invalidate()
        hideTimer = nil
        let look = SpellLook(config, isError: isError)
        if window.isVisible, let message, message.look.effect == look.effect, message.look.theme.config == look.theme.config {
            message.text = text // keeps the emblem turning, e.g. while a download counts up
        } else {
            let new = SpellMessage(text, look: look)
            message = new
            window.contentView = new
        }
        guard let message else { return }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let size = message.size(maxWidth: area.width - 20)
            // The plate is what should be placed, not the glow around it.
            let margin = SpellPlate.margin
            var origin = NSPoint(x: area.midX - size.width / 2, y: area.minY + 40 - margin)
            if place == .pointer {
                origin.x = min(max(mouse.x - size.width / 2, area.minX + 10 - margin), area.maxX - size.width - 10 + margin)
                origin.y = mouse.y - size.height - 28 + margin
                if origin.y + margin < area.minY + 8 { origin.y = mouse.y + 28 - margin }
            }
            window.setFrame(NSRect(x: round(origin.x), y: round(origin.y), width: size.width, height: size.height), display: true)
        }
        window.orderFrontRegardless()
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

/// The emblem and one line of text on a plate.
final class SpellMessage: NSView {
    let look: SpellLook
    private let plate: SpellPlate
    private let emblem: SpellEmblem
    private let label = NSTextField(labelWithString: "")
    private static let emblemSide: CGFloat = 38, pad: CGFloat = 8

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; needsLayout = true }
    }

    init(_ text: String, look: SpellLook) {
        self.look = look
        plate = SpellPlate(look)
        emblem = SpellEmblem(look, side: Self.emblemSide)
        super.init(frame: .zero)
        emblem.translatesAutoresizingMaskIntoConstraints = true
        label.font = look.theme.footerFont
        label.textColor = look.theme.config.foreground.nsColor
        label.lineBreakMode = .byTruncatingTail
        for view in [plate, emblem, label] { addSubview(view) }
        self.text = text
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func size(maxWidth: CGFloat) -> NSSize {
        let height = Self.emblemSide + Self.pad * 2
        let width = Self.pad * 2 + Self.emblemSide + 8 + label.intrinsicContentSize.width + height * 0.35
        return NSSize(width: min(maxWidth, ceil(width) + SpellPlate.margin * 2), height: height + SpellPlate.margin * 2)
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        let box = bounds.insetBy(dx: SpellPlate.margin, dy: SpellPlate.margin)
        emblem.frame = NSRect(x: box.minX + Self.pad, y: box.midY - Self.emblemSide / 2, width: Self.emblemSide, height: Self.emblemSide)
        let h = label.intrinsicContentSize.height
        let x = emblem.frame.maxX + 8
        label.frame = NSRect(x: x, y: round(box.midY - h / 2), width: max(0, box.maxX - x - box.height * 0.2), height: h)
    }
}
