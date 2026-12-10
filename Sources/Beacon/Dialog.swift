import AppKit
import BeaconCore

/// How Beacon's messages and windows look: like the launcher.
struct DialogLook {
    var theme: Theme
    var isError: Bool

    init(_ config: Config, isError: Bool = false) {
        theme = Theme(config.appearance)
        self.isError = isError
    }

    var titleColor: NSColor { (isError ? theme.config.error : theme.config.foreground).nsColor }

    /// A frame for text fields, so that it is clear where to type.
    func fieldBox() -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = min(8, CGFloat(theme.config.cornerRadius))
        box.layer?.cornerCurve = .continuous
        box.layer?.borderWidth = 1
        box.layer?.borderColor = theme.config.border.cgColor
        box.layer?.backgroundColor = theme.config.selection.nsColor.withAlphaComponent(0.35).cgColor
        return box
    }
}

/// The launcher's background: its color, border, corners, and the blur if that is on.
final class DialogPlate: NSView {
    init(_ look: DialogLook, cornerRadius: CGFloat? = nil) {
        super.init(frame: .zero)
        let a = look.theme.config
        wantsLayer = true
        layer?.cornerRadius = cornerRadius ?? CGFloat(a.cornerRadius)
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = CGFloat(a.borderWidth)
        layer?.borderColor = (look.isError ? a.error : a.border).cgColor
        layer?.backgroundColor = a.glass ? a.background.nsColor.withAlphaComponent(a.background.a * 0.55).cgColor : a.background.cgColor
        guard a.glass else { return }
        let glass = NSVisualEffectView(frame: bounds)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.autoresizingMask = [.width, .height]
        addSubview(glass)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

/// A label with its key, as in the launcher's footer, but to click. It lights up under the mouse.
final class DialogButton: NSButton {
    private let look: DialogLook
    private let key: String?
    private let run: () -> Void
    private var isHovered = false { didSet { needsDisplay = true } }

    init(_ title: String, key: String?, look: DialogLook, run: @escaping () -> Void) {
        self.look = look
        self.key = key
        self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(pressed)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func pressed() { run() }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private var lineHeight: CGFloat { Theme.lineHeight(look.theme.footerFont) }
    private var capHeight: CGFloat { round(lineHeight * 1.25) }
    private func capWidth(_ key: String) -> CGFloat { max(capHeight, look.theme.width(of: key, look.theme.footerFont) + 10) }

    override var intrinsicContentSize: NSSize {
        let text = look.theme.width(of: title, look.theme.footerFont)
        return NSSize(width: 16 + text + (key.map { capWidth($0) + 6 } ?? 0), height: capHeight + 8)
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = look.theme.footerFont, a = look.theme.config
        if isHovered || isHighlighted {
            a.selection.nsColor.withAlphaComponent(isHighlighted ? 1 : 0.7).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let color = a.foreground.nsColor
        (title as NSString).draw(at: NSPoint(x: 8, y: floor((bounds.height - lineHeight) / 2)), withAttributes: [.font: font, .foregroundColor: color])
        if let key {
            let width = capWidth(key)
            Keycap.draw(key, in: NSRect(x: bounds.width - 8 - width, y: floor((bounds.height - capHeight) / 2), width: width, height: capHeight),
                        font: font, color: color.withAlphaComponent(0.85))
        }
    }
}

/// A window in the launcher's style: the title where the search field is, then the text, whatever is put in, and
/// a footer with the buttons. Return presses the first button. Escape presses the last one, or the first
/// where the last isn't a way out. Like the launcher it leaves the app underneath active.
@MainActor
final class DialogPanel: NSPanel {
    struct Action {
        var title: String
        var run: () -> Void = {}
    }

    /// Open panels stay alive until they are closed.
    private static var open: Set<DialogPanel> = []
    private let onReturn: Action?
    private let onEscape: Action?

    /// Shows an alert. Every button closes it.
    static func alert(_ title: String, _ text: String, look: DialogLook, actions: [Action] = [Action(title: "OK")]) {
        DialogPanel(title: title, text: text, look: look, actions: actions).present()
    }

    init(title: String, text: String, look: DialogLook, content: NSView? = nil, width: CGFloat = 520,
         actions: [Action], lastIsCancel: Bool = true) {
        onReturn = actions.first
        onEscape = lastIsCancel ? actions.last : actions.first
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.title = title
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        appearance = NSAppearance(named: look.theme.config.background.isDark ? .darkAqua : .aqua)

        let theme = look.theme, a = theme.config
        let heading = NSTextField(labelWithString: title)
        heading.font = theme.searchFont
        heading.textColor = look.titleColor
        heading.lineBreakMode = .byTruncatingTail
        let body = NSTextField(wrappingLabelWithString: text)
        body.font = theme.footerFont
        body.textColor = a.foreground.nsColor
        body.isSelectable = false
        let buttons = NSStackView()
        buttons.spacing = 6
        // The main button is at the right, as everywhere on the Mac.
        for (i, action) in actions.enumerated().reversed() {
            let key = i == 0 ? "↩" : lastIsCancel && i == actions.count - 1 ? "⎋" : nil
            buttons.addArrangedSubview(DialogButton(action.title, key: key, look: look) { [weak self] in
                self?.close()
                action.run()
            })
        }
        func divider() -> NSView {
            let line = NSView()
            line.wantsLayer = true
            line.layer?.backgroundColor = a.border.cgColor
            return line
        }
        let top = divider(), bottom = divider()

        let plate = DialogPlate(look)
        let edge = CGFloat(a.padding) * 2 + 4
        for view in [heading, top, body, bottom, buttons] + (content.map { [$0] } ?? []) {
            view.translatesAutoresizingMaskIntoConstraints = false
            plate.addSubview(view)
        }
        body.setContentCompressionResistancePriority(.required, for: .vertical)
        // A wrapping label needs its width to know its height.
        body.preferredMaxLayoutWidth = width - edge * 2
        let footerHeight = round(CGFloat(a.rowHeight) + CGFloat(a.padding))
        var constraints = [
            plate.widthAnchor.constraint(equalToConstant: width),
            heading.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: edge),
            heading.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -edge),
            heading.centerYAnchor.constraint(equalTo: plate.topAnchor, constant: theme.searchBarHeight / 2),
            top.topAnchor.constraint(equalTo: plate.topAnchor, constant: theme.searchBarHeight),
            body.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            body.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 16),
            bottom.topAnchor.constraint(equalTo: (content ?? body).bottomAnchor, constant: 18),
            bottom.bottomAnchor.constraint(equalTo: plate.bottomAnchor, constant: -footerHeight),
            buttons.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -CGFloat(a.padding)),
            buttons.centerYAnchor.constraint(equalTo: bottom.bottomAnchor, constant: footerHeight / 2),
        ]
        for line in [top, bottom] {
            constraints += [line.heightAnchor.constraint(equalToConstant: 1), line.leadingAnchor.constraint(equalTo: plate.leadingAnchor),
                            line.trailingAnchor.constraint(equalTo: plate.trailingAnchor)]
        }
        if let content {
            constraints += [
                content.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
                content.topAnchor.constraint(equalTo: body.bottomAnchor, constant: 16),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        contentView = plate
        setContentSize(plate.fittingSize)
    }

    override var canBecomeKey: Bool { true }

    /// Only keys that no text field took arrive here.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: press(onReturn)
        case 53: press(onEscape)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { press(onEscape) }

    /// Beacon has no Edit menu, which is where these normally come from; a password may be pasted.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let actions: [String: Selector] = ["v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)),
                                           "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:))]
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let action = actions[event.charactersIgnoringModifiers ?? ""] else { return false }
        return firstResponder?.tryToPerform(action, with: nil) ?? false
    }

    private func press(_ action: Action?) {
        close()
        action?.run()
    }

    func present() {
        Self.open.insert(self)
        let mouse = NSEvent.mouseLocation
        if let area = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame {
            setFrameOrigin(NSPoint(x: round(area.midX - frame.width / 2), y: round(area.midY - frame.height / 2 + area.height * 0.12)))
        }
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        invalidateShadow()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
    }

    override func close() {
        super.close()
        Self.open.remove(self)
    }
}

private extension RGBA {
    var isDark: Bool { 0.299 * r + 0.587 * g + 0.114 * b < 0.5 }
}
