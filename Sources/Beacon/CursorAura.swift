import AppKit

/// A ring of shifting light around the mouse pointer while dictation runs: it swells and throws
/// sparks with the voice, and tightens and spins faster while the words are worked out.
/// It never takes focus or clicks.
@MainActor
final class CursorAura {
    enum Mode { case listening, transcribing }

    private let window: NSPanel
    private let view = AuraView(frame: NSRect(x: 0, y: 0, width: AuraView.size, height: AuraView.size))
    private var link: CADisplayLink?
    /// Counts shows, so that a fade that ends late doesn't hide a newer ring.
    private var shows = 0

    init() {
        window = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.level = .popUpMenu // above Beacon's own panel
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = view
    }

    func show(_ mode: Mode) {
        shows += 1
        follow()
        window.orderFrontRegardless()
        view.start(mode)
        if link == nil {
            link = view.displayLink(target: self, selector: #selector(follow))
            link?.add(to: .main, forMode: .common)
        }
    }

    /// The loudness of the voice, 0...1.
    func setLevel(_ level: CGFloat) { view.setLevel(level) }

    func hide() {
        guard link != nil else { return }
        let show = shows
        view.fadeOut { [weak self] in
            guard let self, self.shows == show else { return }
            self.link?.invalidate()
            self.link = nil
            self.window.orderOut(nil)
            self.view.stop()
        }
    }

    @objc private func follow() {
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: mouse.x - AuraView.size / 2, y: mouse.y - AuraView.size / 2))
    }
}

final class AuraView: NSView {
    static let size: CGFloat = 180
    private static let ringRadius: CGFloat = 30

    /// Scales with the voice and fades; holds the rings and the sparks.
    private let stage = CALayer()
    private let halo = AuraView.ring(inner: 10, peak: 30, outer: 62, opacity: 0.55)
    private let core = AuraView.ring(inner: 26, peak: 30, outer: 34, opacity: 1)
    private let sparks = CAEmitterLayer()

    private static let colors: [NSColor] = [
        NSColor(srgbRed: 0.55, green: 0.36, blue: 1.00, alpha: 1), // violet
        NSColor(srgbRed: 1.00, green: 0.42, blue: 0.80, alpha: 1), // pink
        NSColor(srgbRed: 1.00, green: 0.72, blue: 0.42, alpha: 1), // gold
        NSColor(srgbRed: 0.36, green: 0.90, blue: 0.92, alpha: 1), // cyan
        NSColor(srgbRed: 0.32, green: 0.55, blue: 1.00, alpha: 1), // blue
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        stage.frame = bounds
        stage.opacity = 0
        stage.addSublayer(halo)
        stage.addSublayer(core)

        sparks.frame = bounds
        sparks.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
        sparks.emitterSize = CGSize(width: Self.ringRadius * 2, height: Self.ringRadius * 2)
        sparks.emitterShape = .circle
        sparks.emitterMode = .outline
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = Self.colors.map { color in
            let cell = CAEmitterCell()
            cell.contents = Self.sparkImage
            cell.color = color.cgColor
            cell.birthRate = 14
            cell.lifetime = 0.8
            cell.lifetimeRange = 0.4
            cell.velocity = 26
            cell.velocityRange = 18
            cell.emissionRange = .pi * 2
            cell.scale = 0.22
            cell.scaleRange = 0.14
            cell.scaleSpeed = -0.18
            cell.alphaSpeed = -1
            return cell
        }
        stage.addSublayer(sparks)
        layer?.addSublayer(stage)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func start(_ mode: CursorAura.Mode) {
        animate(0.2) { stage.opacity = 1 }
        switch mode {
        case .listening:
            setLevel(0)
            spin(secondsPerTurn: 4)
        case .transcribing:
            animate(0.2) { stage.transform = CATransform3DMakeScale(0.7, 0.7, 1) }
            sparks.birthRate = 0
            spin(secondsPerTurn: 0.8)
        }
    }

    func setLevel(_ level: CGFloat) {
        let scale = 0.85 + 0.45 * level
        animate(0.12) {
            stage.transform = CATransform3DMakeScale(scale, scale, 1)
            halo.opacity = Float(0.55 + 0.45 * level)
        }
        sparks.birthRate = Self.calm ? 0 : Float(0.15 + 1.6 * level)
    }

    func fadeOut(then done: @escaping @MainActor () -> Void) {
        sparks.birthRate = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        animate(0.25) {
            stage.opacity = 0
            if !Self.calm { stage.transform = CATransform3DMakeScale(1.5, 1.5, 1) }
        }
        CATransaction.commit()
    }

    func stop() {
        for ring in [halo, core] { ring.sublayers?.first?.removeAllAnimations() }
    }

    /// System Settings › Accessibility › Display › Reduce motion: no spinning and no sparks.
    private static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func animate(_ duration: TimeInterval, _ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        changes()
        CATransaction.commit()
    }

    /// Turns the colors, starting from where they are now.
    private func spin(secondsPerTurn: TimeInterval) {
        for (ring, direction) in [(halo, -1.0), (core, 1.0)] {
            guard let colors = ring.sublayers?.first else { continue }
            let from = colors.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            colors.removeAllAnimations()
            guard !Self.calm else { continue }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = from
            turn.toValue = from + direction * 2 * .pi
            turn.duration = secondsPerTurn
            turn.repeatCount = .infinity
            colors.add(turn, forKey: "spin")
        }
    }

    /// A color wheel seen through a soft ring; the wheel is the only sublayer, so it can turn by itself.
    private static func ring(inner: CGFloat, peak: CGFloat, outer: CGFloat, opacity: Float) -> CALayer {
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let wheel = CAGradientLayer()
        wheel.type = .conic
        wheel.frame = bounds
        wheel.startPoint = CGPoint(x: 0.5, y: 0.5)
        wheel.endPoint = CGPoint(x: 0.5, y: 0)
        wheel.colors = (colors + [colors[0]]).map(\.cgColor)

        let mask = CAGradientLayer()
        mask.type = .radial
        mask.frame = bounds
        mask.startPoint = CGPoint(x: 0.5, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 1)
        // Eased stops: straight ones show as a hard edge where they meet.
        let stops: [(CGFloat, CGFloat)] = [
            (0, 0), (inner, 0), ((inner + peak) / 2, 0.3), (peak, 1), ((peak * 2 + outer) / 3, 0.4),
            ((peak + outer * 2) / 3, 0.1), (outer, 0), (size / 2, 0),
        ]
        mask.colors = stops.map { NSColor.black.withAlphaComponent($0.1).cgColor }
        mask.locations = stops.map { NSNumber(value: Double($0.0 / (size / 2))) }

        let ring = CALayer()
        ring.frame = bounds
        ring.opacity = opacity
        ring.mask = mask
        ring.addSublayer(wheel)
        return ring
    }

    /// A soft white dot that the emitter tints.
    private static let sparkImage: CGImage? = {
        let side = 32
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let glow = CGGradient(colorsSpace: space, colors: [
                  NSColor.white.cgColor, NSColor.white.withAlphaComponent(0.35).cgColor, NSColor.white.withAlphaComponent(0).cgColor,
              ] as CFArray, locations: [0, 0.35, 1]) else { return nil }
        let center = CGPoint(x: side / 2, y: side / 2)
        ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(side) / 2, options: [])
        return ctx.makeImage()
    }()
}
