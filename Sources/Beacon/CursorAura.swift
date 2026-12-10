import AppKit
import BeaconCore

/// A green time spell around the mouse pointer while dictation runs: clock rings, star signs and
/// orbits that swell and throw sparks with the voice, and run backwards, fast, while the words are
/// worked out.
/// It never takes focus or clicks.
@MainActor
final class CursorAura {
    enum Mode { case listening, transcribing }

    private let window: NSPanel
    private var view: AuraView
    private var effect: Config.Effect
    private var link: CADisplayLink?
    /// Counts shows, so that a fade that ends late doesn't hide a newer ring.
    private var shows = 0

    init(_ effect: Config.Effect) {
        self.effect = effect
        view = AuraView(effect)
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

    /// Takes effect the next time the ring shows.
    func apply(_ new: Config.Effect) {
        guard new != effect else { return }
        effect = new
        if link != nil { tearDown() }
        view = AuraView(new)
        window.setContentSize(view.frame.size)
        window.contentView = view
    }

    func show(_ mode: Mode) {
        guard effect.enabled else { return }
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
            self.tearDown()
        }
    }

    private func tearDown() {
        link?.invalidate()
        link = nil
        window.orderOut(nil)
        view.stop()
    }

    @objc private func follow() {
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: mouse.x - window.frame.width / 2, y: mouse.y - window.frame.height / 2))
    }
}

final class AuraView: NSView {
    static let size: CGFloat = 240
    private static let center = CGPoint(x: size / 2, y: size / 2)

    /// The diameter of an emblem, which leaves out the outer glow and what is too fine to see in small.
    static let emblemSize: CGFloat = 132

    private let effect: Config.Effect
    private let isEmblem: Bool
    private let glow: NSColor
    private let bright: NSColor

    /// One layer that turns, with the seconds a turn takes while listening; negative is clockwise.
    private struct Turning {
        let layer: CALayer
        let seconds: Double
    }

    /// Scales with the voice and fades; holds everything else.
    private let stage = CALayer()
    private let halo = CAGradientLayer()
    private let sparks = CAEmitterLayer()
    private var turning: [Turning] = []

    init(_ effect: Config.Effect, isEmblem: Bool = false) {
        self.effect = effect
        self.isEmblem = isEmblem
        glow = effect.glow
        bright = effect.bright
        let side = Self.size * CGFloat(effect.size)
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        let bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        stage.frame = bounds
        stage.opacity = 0

        halo.type = .radial
        halo.frame = bounds
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        // Clear in the middle, so that what is under the pointer stays readable.
        halo.colors = [0, 0.05, 0.38, 0.16, 0.05, 0].map { glow.withAlphaComponent($0).cgColor }
        halo.locations = [0, 0.16, 0.36, 0.58, 0.78, 1]
        stage.addSublayer(halo)

        add(clockRing(), seconds: -24)
        if !isEmblem { add(signRing(), seconds: 18) }
        add(star(), seconds: -11)
        add(hands(), seconds: -5)
        addOrbit(tilt: 1.15, around: (1, 0.35), seconds: 3.2)
        addOrbit(tilt: 1.15, around: (-0.35, 1), seconds: -4.1)

        sparks.frame = bounds
        sparks.emitterPosition = Self.center
        sparks.emitterSize = CGSize(width: 116, height: 116)
        sparks.emitterShape = .circle
        sparks.emitterMode = .outline
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = [glow, bright].map { color in
            let cell = CAEmitterCell()
            cell.contents = Self.sparkImage
            cell.color = color.cgColor
            cell.birthRate = 34
            cell.lifetime = 0.8
            cell.lifetimeRange = 0.4
            cell.velocity = 22
            cell.velocityRange = 18
            cell.emissionRange = .pi * 2
            cell.scale = 0.2
            cell.scaleRange = 0.14
            cell.scaleSpeed = -0.16
            cell.alphaSpeed = -1
            return cell
        }
        stage.addSublayer(sparks)
        // The parts are laid out for the standard size and scaled as a whole.
        let zoom = CALayer()
        zoom.anchorPoint = .zero
        zoom.bounds = bounds
        zoom.transform = CATransform3DMakeScale(CGFloat(effect.size), CGFloat(effect.size), 1)
        zoom.addSublayer(stage)
        layer?.addSublayer(zoom)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func start(_ mode: CursorAura.Mode) {
        animate(0.2) { stage.opacity = 1 }
        switch mode {
        case .listening:
            setLevel(0)
            turn(speed: 1)
        case .transcribing:
            animate(0.2) { stage.transform = CATransform3DMakeScale(0.75, 0.75, 1) }
            sparks.birthRate = 0
            turn(speed: -7)
        }
    }

    func setLevel(_ level: CGFloat) {
        let scale = isEmblem ? Self.emblemSize / (78 * 2) : 0.78 + 0.4 * level
        animate(0.12) {
            stage.transform = CATransform3DMakeScale(scale, scale, 1)
            halo.opacity = Float(0.6 + 0.4 * level)
        }
        sparks.birthRate = Self.calm || !effect.sparks ? 0 : Float(0.12 + 1.5 * level)
    }

    func fadeOut(then done: @escaping @MainActor () -> Void) {
        sparks.birthRate = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        animate(0.25) {
            stage.opacity = 0
            if !Self.calm { stage.transform = CATransform3DMakeScale(1.35, 1.35, 1) }
        }
        CATransaction.commit()
    }

    func stop() {
        for part in turning { part.layer.removeAllAnimations() }
    }

    /// System Settings › Accessibility › Display › Reduce motion: no turning and no sparks.
    private static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func animate(_ duration: TimeInterval, _ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        changes()
        CATransaction.commit()
    }

    /// Turns every part from where it is now; a negative speed runs time backwards.
    private func turn(speed: Double) {
        let speed = speed * effect.speed
        for part in turning {
            let from = part.layer.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            part.layer.removeAllAnimations()
            guard !Self.calm else { continue }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = from
            turn.toValue = from + (part.seconds * speed < 0 ? -2 : 2) * Double.pi
            turn.duration = abs(part.seconds / speed)
            turn.repeatCount = .infinity
            part.layer.add(turn, forKey: "turn")
        }
    }

    // MARK: Parts

    private func add(_ layer: CALayer, seconds: Double) {
        stage.addSublayer(layer)
        turning.append(Turning(layer: layer, seconds: seconds))
    }

    /// A tilted circle with a bright bead running along it, like a ring of an armillary sphere.
    private func addOrbit(tilt: CGFloat, around axis: (CGFloat, CGFloat), seconds: Double) {
        let path = CGMutablePath()
        path.addEllipse(in: Self.circle(66))
        let orbit = glowing(path, width: 0.8, opacity: 0.6)
        let bead = CALayer()
        bead.contents = Self.sparkImage.flatMap { Self.tinted($0, bright) }
        bead.frame = CGRect(x: Self.center.x + 66 - 7, y: Self.center.y - 7, width: 14, height: 14)
        orbit.addSublayer(bead)

        let plane = CALayer()
        plane.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        plane.transform = CATransform3DMakeRotation(tilt, axis.0, axis.1, 0)
        plane.addSublayer(orbit)
        stage.addSublayer(plane)
        turning.append(Turning(layer: orbit, seconds: seconds))
    }

    /// Two circles with sixty marks between them, every fifth one longer.
    private func clockRing() -> CALayer {
        let path = CGMutablePath()
        path.addEllipse(in: Self.circle(78))
        path.addEllipse(in: Self.circle(70))
        for i in 0..<60 where !isEmblem || i % 5 == 0 {
            let angle = CGFloat(i) * .pi / 30
            path.move(to: Self.point(78, angle))
            path.addLine(to: Self.point(i % 5 == 0 ? 70 : 75, angle))
        }
        return glowing(path, width: 0.9, opacity: 0.9)
    }

    /// The signs of the sun, the moon and the planets around a circle.
    private func signRing() -> CALayer {
        let path = CGMutablePath()
        let font = CTFontCreateWithName("Apple Symbols" as CFString, 15, nil)
        let signs = Array("☉☽☿♀♁♂♃♄♅♆☉☽☿♀♁♂♃♄♅♆").map(String.init)
        for (i, sign) in signs.enumerated() {
            var units = Array(sign.utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            guard CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count),
                  let outline = CTFontCreatePathForGlyph(font, glyphs[0], nil) else { continue }
            let box = outline.boundingBox
            let angle = CGFloat(i) / CGFloat(signs.count) * 2 * .pi
            let spot = Self.point(60, angle)
            let place = CGAffineTransform(translationX: -box.midX, y: -box.midY)
                .concatenating(CGAffineTransform(rotationAngle: angle - .pi / 2))
                .concatenating(CGAffineTransform(translationX: spot.x, y: spot.y))
            path.addPath(outline, transform: place)
        }
        let layer = glowing(path, width: 0.3, opacity: 0.95)
        (layer.sublayers?.last as? CAShapeLayer)?.fillColor = bright.cgColor
        return layer
    }

    /// Three squares turned against each other inside a circle.
    private func star() -> CALayer {
        let path = CGMutablePath()
        path.addEllipse(in: Self.circle(50))
        for turn in 0..<3 {
            path.addLines(between: (0..<4).map { Self.point(50, (CGFloat($0) / 4 + CGFloat(turn) / 12) * 2 * .pi) })
            path.closeSubpath()
        }
        return glowing(path, width: 0.9, opacity: 0.85)
    }

    /// A short and a long clock hand, outside the middle that belongs to the pointer.
    private func hands() -> CALayer {
        let path = CGMutablePath()
        for (angle, length) in [(CGFloat.pi / 2, CGFloat(70)), (-CGFloat.pi / 5, 52)] {
            path.move(to: Self.point(30, angle - 0.07))
            path.addLine(to: Self.point(length, angle))
            path.addLine(to: Self.point(30, angle + 0.07))
            path.closeSubpath()
        }
        let layer = glowing(path, width: 1, opacity: 1)
        (layer.sublayers?.last as? CAShapeLayer)?.fillColor = bright.cgColor
        return layer
    }

    /// `path` as a thin bright line over a wide faint one, which looks like a glow and costs no blur.
    private func glowing(_ path: CGPath, width: CGFloat, opacity: Float) -> CALayer {
        let layer = CALayer()
        layer.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        layer.opacity = opacity
        for (extra, color) in [(5.0, glow.withAlphaComponent(0.14)), (2.2, glow.withAlphaComponent(0.4)), (0, bright)] {
            let line = CAShapeLayer()
            line.frame = layer.bounds
            line.path = path
            line.fillColor = nil
            line.strokeColor = color.cgColor
            line.lineWidth = isEmblem ? (width + extra * 0.6) * 1.9 : width + extra
            line.lineJoin = .round
            line.contentsScale = 2 * CGFloat(max(1, effect.size))
            layer.addSublayer(line)
        }
        return layer
    }

    private static func circle(_ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private static func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    private static func tinted(_ image: CGImage, _ color: NSColor) -> CGImage? {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: rect)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        return ctx.makeImage()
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
