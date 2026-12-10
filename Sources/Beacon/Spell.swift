import AppKit
import BeaconCore

extension Config.Effect {
    var glow: NSColor { color.nsColor }
    /// The thin lines: the same color, nearly white-hot.
    var bright: NSColor { glow.blended(withFraction: 0.42, of: .white) ?? glow }
}

/// How Beacon's messages and windows look: the launcher's background and font, with lines that glow
/// like the spell around the mouse pointer.
struct SpellLook {
    var theme: Theme
    var effect: Config.Effect

    init(_ config: Config, isError: Bool = false) {
        theme = Theme(config.appearance)
        effect = config.effect
        if isError { effect.color = config.appearance.error }
    }
}

/// A rounded plate with a glowing outline. It leaves `margin` around itself for the glow.
final class SpellPlate: NSView {
    static let margin: CGFloat = 22

    private let radius: CGFloat?
    private let lines: [CAShapeLayer]

    /// Without a radius the ends are round.
    init(_ look: SpellLook, radius: CGFloat? = nil) {
        self.radius = radius
        let effect = look.effect
        lines = [(16.0, 0.06), (9, 0.12), (4, 0.35), (1.2, 1)].map { width, alpha in
            let line = CAShapeLayer()
            line.fillColor = nil
            line.lineWidth = width
            line.strokeColor = (width < 2 ? effect.bright : effect.glow.withAlphaComponent(alpha)).cgColor
            return line
        }
        super.init(frame: .zero)
        wantsLayer = true
        for line in lines { layer?.addSublayer(line) }
        // The background is under the sharp line and over the glow's inner half, so text stays readable.
        lines[2].fillColor = look.theme.config.background.nsColor.withAlphaComponent(0.94).cgColor
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let box = bounds.insetBy(dx: Self.margin, dy: Self.margin)
        guard box.width > 0, box.height > 0 else { return }
        let r = min(radius ?? .infinity, box.height / 2, box.width / 2)
        let path = CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for line in lines { line.path = path }
        CATransaction.commit()
    }
}

/// The spell in small, as the emblem of a message.
final class SpellEmblem: NSView {
    private let aura: AuraView

    init(_ look: SpellLook, side: CGFloat) {
        var effect = look.effect
        effect.size = Double(side / AuraView.emblemSize)
        effect.sparks = false
        aura = AuraView(effect, isEmblem: true)
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(aura)
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: side), heightAnchor.constraint(equalToConstant: side)])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        // The glow reaches past the edge.
        aura.setFrameOrigin(NSPoint(x: (bounds.width - aura.frame.width) / 2, y: (bounds.height - aura.frame.height) / 2))
    }

    /// Animations only run in a window, so they start with it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { aura.start(.listening) } else { aura.stop() }
    }
}

/// A button as an outlined capsule; the main one is filled.
final class SpellButton: NSButton {
    private let look: SpellLook
    private let isMain: Bool
    private let run: () -> Void

    init(_ title: String, look: SpellLook, isMain: Bool, run: @escaping () -> Void) {
        self.look = look
        self.isMain = isMain
        self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        target = self
        action = #selector(pressed)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func pressed() { run() }

    override var intrinsicContentSize: NSSize {
        let font = look.theme.footerFont
        return NSSize(width: look.theme.width(of: title, font) + 30, height: round(Theme.lineHeight(font) * 1.8))
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = look.theme.footerFont
        let capsule = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: bounds.height / 2 - 1, yRadius: bounds.height / 2 - 1)
        look.effect.glow.withAlphaComponent(isHighlighted ? 0.55 : isMain ? 0.3 : 0.06).setFill()
        capsule.fill()
        look.effect.bright.withAlphaComponent(isMain ? 1 : 0.5).setStroke()
        capsule.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: look.theme.config.foreground.nsColor]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }
}

/// A window in the spell's style: emblem, title, text, whatever is put in, and buttons. Return presses
/// the first button. Escape presses the last one, or the first where the last isn't a way out.
/// Like the launcher it leaves the app underneath active.
@MainActor
final class SpellPanel: NSPanel {
    struct Action {
        var title: String
        var run: () -> Void = {}
    }

    /// Open panels stay alive until they are closed.
    private static var open: Set<SpellPanel> = []
    private let onReturn: Action?
    private let onEscape: Action?

    /// Shows an alert. Every button closes it.
    static func alert(_ title: String, _ text: String, look: SpellLook, actions: [Action] = [Action(title: "OK")]) {
        SpellPanel(title: title, text: text, look: look, actions: actions).present()
    }

    init(title: String, text: String, look: SpellLook, content: NSView? = nil, width: CGFloat = 480,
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
        hasShadow = false // the glow takes its place
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        let a = look.theme.config
        let heading = NSTextField(labelWithString: title)
        heading.font = look.theme.searchFont
        heading.textColor = look.effect.bright
        heading.lineBreakMode = .byTruncatingTail
        let body = NSTextField(wrappingLabelWithString: text)
        body.font = look.theme.footerFont
        body.textColor = a.foreground.nsColor
        body.isSelectable = false
        let emblem = SpellEmblem(look, side: 64)
        let buttons = NSStackView()
        buttons.spacing = 10
        // The main button is at the right, as everywhere on the Mac.
        for (i, action) in actions.enumerated().reversed() {
            buttons.addArrangedSubview(SpellButton(action.title, look: look, isMain: i == 0) { [weak self] in
                self?.close()
                action.run()
            })
        }

        let plate = SpellPlate(look, radius: max(14, CGFloat(a.cornerRadius)))
        let edge = SpellPlate.margin + 20
        var views: [NSView] = [emblem, heading, body, buttons]
        if let content { views.append(content) }
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            plate.addSubview(view)
        }
        body.setContentCompressionResistancePriority(.required, for: .vertical)
        var constraints = [
            plate.widthAnchor.constraint(equalToConstant: width + SpellPlate.margin * 2),
            emblem.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: edge),
            emblem.topAnchor.constraint(equalTo: plate.topAnchor, constant: edge),
            heading.leadingAnchor.constraint(equalTo: emblem.trailingAnchor, constant: 18),
            heading.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -edge),
            heading.topAnchor.constraint(equalTo: emblem.topAnchor),
            body.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            body.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 8),
            buttons.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: plate.bottomAnchor, constant: -edge),
        ]
        var above: NSView = body
        if let content {
            constraints += [
                content.leadingAnchor.constraint(equalTo: emblem.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
                content.topAnchor.constraint(greaterThanOrEqualTo: emblem.bottomAnchor, constant: 14),
                content.topAnchor.constraint(greaterThanOrEqualTo: body.bottomAnchor, constant: 14),
            ]
            above = content
        }
        constraints += [
            buttons.topAnchor.constraint(greaterThanOrEqualTo: above.bottomAnchor, constant: 18),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: emblem.bottomAnchor, constant: 8),
        ]
        // As small as the parts allow.
        let tight = plate.heightAnchor.constraint(equalToConstant: 0)
        tight.priority = .defaultLow
        NSLayoutConstraint.activate(constraints + [tight])
        // A wrapping label needs its width to know its height.
        body.preferredMaxLayoutWidth = width - 20 * 2 - 64 - 18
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
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; animator().alphaValue = 1 }
    }

    override func close() {
        super.close()
        Self.open.remove(self)
    }
}
