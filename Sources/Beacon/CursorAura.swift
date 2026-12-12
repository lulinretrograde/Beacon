import AppKit
import BeaconCore

/// A color and its two neighbors on the color wheel, as bright as the screen can show them.
private struct Neon {
    struct Tone {
        var hue, saturation, brightness: Double

        /// `white` is how much of it is white-hot.
        func color(white: Double = 0) -> NSColor {
            let color = NSColor(colorSpace: .sRGB, hue: hue - floor(hue), saturation: saturation, brightness: brightness, alpha: 1)
            return white == 0 ? color : color.blended(withFraction: white, of: .white) ?? color
        }
    }

    var tones: [Tone]

    init(_ color: RGBA) {
        let c = color.nsColor
        // Gray stays gray; everything else shines.
        let saturation = c.saturationComponent < 0.15 ? Double(c.saturationComponent) : max(0.92, Double(c.saturationComponent))
        tones = [0, 0.12, -0.1].map { Tone(hue: Double(c.hueComponent) + $0, saturation: saturation, brightness: 1) }
    }

    func mixed(with other: Neon, _ part: Double) -> Neon {
        var out = self
        // All tones turn the same way around, the shorter one, and so keep their order.
        var turn = other.tones[0].hue - tones[0].hue
        turn -= turn.rounded()
        for i in tones.indices {
            out.tones[i].hue += (turn + (other.tones[i].hue - other.tones[0].hue) - (tones[i].hue - tones[0].hue)) * part
            out.tones[i].saturation += (other.tones[i].saturation - tones[i].saturation) * part
        }
        return out
    }

    /// All the way around a circle and back to where it began.
    func ring(white: Double = 0) -> [CGColor] { [0, 1, 0, 2, 0].map { tones[$0].color(white: white).cgColor } }

    /// From the middle, which is clear so that what is under the pointer stays readable, to the edge.
    func halo() -> [CGColor] {
        [(0, 0), (0, 0.06), (0, 0.5), (1, 0.26), (2, 0.1), (2, 0)].map { tones[$0].color().withAlphaComponent($1).cgColor }
    }
}

/// Turning colors that show only where the shapes are.
@MainActor
private final class Ink {
    let layer = CALayer()
    let shapes = CALayer()
    let colors = CAGradientLayer()

    init(size: CGFloat) {
        layer.frame = CGRect(x: 0, y: 0, width: size, height: size)
        shapes.frame = layer.bounds
        // Large enough to cover the corners while it turns.
        colors.frame = layer.bounds.insetBy(dx: -size / 4, dy: -size / 4)
        colors.type = .conic
        colors.startPoint = CGPoint(x: 0.5, y: 0.5)
        colors.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(colors)
        layer.mask = shapes
    }
}

/// A neon time spell around the mouse pointer while dictation runs: clock rings, star signs and
/// orbits that swell and throw sparks with the voice, and run backwards, fast, while the words are
/// worked out. Every stage has its own colors, and they flow into each other.
/// It never takes focus or clicks.
@MainActor
final class CursorAura {
    enum Mode { case starting, listening, transcribing, done, failed }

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
        window.level = .popUpMenu // above Beacon's own windows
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

    /// Shows how it ended for a moment, then fades.
    func finish(_ mode: Mode) {
        guard link != nil else { return }
        shows += 1
        let show = shows
        view.start(mode)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            MainActor.assumeIsolated { if let self, self.shows == show { self.hide() } }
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

    private let effect: Config.Effect

    /// One layer that turns, with the seconds a turn takes while listening; negative is clockwise.
    private struct Turning {
        let layer: CALayer
        let seconds: Double
    }

    /// Scales with the voice and fades; holds everything else.
    private let stage = CALayer()
    private let halo = CAGradientLayer()
    private let sparks = CAEmitterLayer()
    /// The same drawing twice: wide lines for the glow, and thin, nearly white ones on top, as in a neon
    /// tube. Both only cut out what shows of the colors behind them, so those can flow freely.
    private let glow: Ink
    private let core: Ink
    private var turning: [Turning] = []
    private var neon: Neon
    private var isVisible = false

    init(_ effect: Config.Effect) {
        self.effect = effect
        neon = Neon(effect.color)
        glow = Ink(size: Self.size)
        core = Ink(size: Self.size)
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
        halo.locations = [0, 0.16, 0.36, 0.58, 0.78, 1]
        stage.addSublayer(halo)
        for ink in [glow, core] {
            stage.addSublayer(ink.layer)
            turning.append(Turning(layer: ink.colors, seconds: 7))
        }

        add(clockRing, seconds: -24)
        add(signRing, seconds: 18)
        add(star, seconds: -11)
        add(hands, seconds: -5)
        addOrbit(tilt: 1.15, around: (1, 0.35), seconds: 3.2)
        addOrbit(tilt: 1.15, around: (-0.35, 1), seconds: -4.1)

        sparks.frame = bounds
        sparks.emitterPosition = Self.center
        sparks.emitterSize = CGSize(width: 116, height: 116)
        sparks.emitterShape = .circle
        sparks.emitterMode = .outline
        sparks.renderMode = .additive
        sparks.birthRate = 0
        sparks.emitterCells = Self.sparkNames.map { name in
            let cell = CAEmitterCell()
            cell.name = name
            cell.contents = Self.sparkImage
            cell.birthRate = 26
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
        paint(neon)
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
        let new = Neon(color(of: mode))
        // Nothing to flow from when it has just appeared.
        if isVisible { flow(to: new, during: mode == .done || mode == .failed ? 0.25 : 0.7) } else { paint(new) }
        neon = new
        isVisible = true
        animate(0.2) { stage.opacity = 1 }
        switch mode {
        case .starting:
            animate(0.2) { stage.transform = CATransform3DMakeScale(0.7, 0.7, 1) }
            sparks.birthRate = 0
            turn(speed: 0.5)
        case .listening:
            setLevel(0)
            turn(speed: 1)
        case .transcribing:
            animate(0.35) { stage.transform = CATransform3DMakeScale(0.75, 0.75, 1) }
            sparks.birthRate = 0
            turn(speed: -7)
        case .done, .failed:
            animate(0.3) {
                halo.opacity = 1
                stage.transform = CATransform3DMakeScale(0.95, 0.95, 1)
            }
            sparks.birthRate = mode == .failed || Self.calm || !effect.sparks ? 0 : 2
            turn(speed: 1)
        }
    }

    private func color(of mode: CursorAura.Mode) -> RGBA {
        switch mode {
        case .starting: effect.starting
        case .listening: effect.color
        case .transcribing: effect.transcribing
        case .done: effect.done
        case .failed: effect.failed
        }
    }

    // MARK: Colors

    private static let sparkNames = ["one", "two", "three"]

    private func paint(_ neon: Neon) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.colors.colors = neon.ring()
        core.colors.colors = neon.ring(white: 0.55)
        halo.colors = neon.halo()
        CATransaction.commit()
        for (name, color) in zip(Self.sparkNames, neon.tones) {
            sparks.setValue(color.color(white: 0.15).cgColor, forKeyPath: "emitterCells.\(name).color")
        }
    }

    /// Goes around the color wheel instead of straight across, where green and violet would meet in gray.
    private func flow(to new: Neon, during seconds: Double) {
        let steps = 16
        let path = (0...steps).map { neon.mixed(with: new, Double($0) / Double(steps)) }
        func run(_ layer: CALayer, _ colors: (Neon) -> [CGColor]) {
            let flow = CAKeyframeAnimation(keyPath: "colors")
            flow.values = path.map(colors)
            flow.duration = seconds
            flow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(flow, forKey: "flow")
        }
        paint(new)
        run(glow.colors) { $0.ring() }
        run(core.colors) { $0.ring(white: 0.55) }
        run(halo) { $0.halo() }
    }

    func setLevel(_ level: CGFloat) {
        let scale = 0.78 + 0.4 * level
        animate(0.12) {
            stage.transform = CATransform3DMakeScale(scale, scale, 1)
            halo.opacity = Float(0.7 + 0.3 * level)
        }
        sparks.birthRate = Self.calm || !effect.sparks ? 0 : Float(0.12 + 1.5 * level)
    }

    func fadeOut(then done: @escaping @MainActor () -> Void) {
        isVisible = false
        sparks.birthRate = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        animate(0.35) {
            stage.opacity = 0
            if !Self.calm { stage.transform = CATransform3DMakeScale(1.35, 1.35, 1) }
        }
        CATransaction.commit()
    }

    func stop() {
        isVisible = false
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
            part.layer.removeAnimation(forKey: "turn")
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

    /// What a part looks like: its outline, whether it is filled, and how thick and strong its lines are.
    private struct Part {
        var path: CGPath
        var isFilled = false
        var width: CGFloat
        var opacity: Float
    }

    private func add(_ part: Part, seconds: Double) {
        for (ink, layer) in layers(of: part) {
            ink.shapes.addSublayer(layer)
            turning.append(Turning(layer: layer, seconds: seconds))
        }
    }

    /// A tilted circle with a bright bead running along it, like a ring of an armillary sphere.
    private func addOrbit(tilt: CGFloat, around axis: (CGFloat, CGFloat), seconds: Double) {
        for (ink, orbit) in layers(of: Part(path: CGPath(ellipseIn: Self.circle(66), transform: nil), width: 0.8, opacity: 0.65)) {
            let side: CGFloat = ink === core ? 12 : 26
            let bead = CALayer()
            bead.contents = Self.sparkImage
            bead.frame = CGRect(x: Self.center.x + 66 - side / 2, y: Self.center.y - side / 2, width: side, height: side)
            orbit.addSublayer(bead)

            let plane = CALayer()
            plane.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
            plane.transform = CATransform3DMakeRotation(tilt, axis.0, axis.1, 0)
            plane.addSublayer(orbit)
            ink.shapes.addSublayer(plane)
            turning.append(Turning(layer: orbit, seconds: seconds))
        }
    }

    /// Two circles with sixty marks between them, every fifth one longer.
    private var clockRing: Part {
        let path = CGMutablePath()
        path.addEllipse(in: Self.circle(78))
        path.addEllipse(in: Self.circle(70))
        for i in 0..<60 {
            let angle = CGFloat(i) * .pi / 30
            path.move(to: Self.point(78, angle))
            path.addLine(to: Self.point(i % 5 == 0 ? 70 : 75, angle))
        }
        return Part(path: path, width: 1, opacity: 1)
    }

    /// The signs of the sun, the moon and the planets around a circle.
    private var signRing: Part {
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
        return Part(path: path, isFilled: true, width: 0.3, opacity: 1)
    }

    /// Three squares turned against each other inside a circle.
    private var star: Part {
        let path = CGMutablePath()
        path.addEllipse(in: Self.circle(50))
        for turn in 0..<3 {
            path.addLines(between: (0..<4).map { Self.point(50, (CGFloat($0) / 4 + CGFloat(turn) / 12) * 2 * .pi) })
            path.closeSubpath()
        }
        return Part(path: path, width: 1, opacity: 0.9)
    }

    /// A short and a long clock hand, outside the middle that belongs to the pointer.
    private var hands: Part {
        let path = CGMutablePath()
        for (angle, length) in [(CGFloat.pi / 2, CGFloat(70)), (-CGFloat.pi / 5, 52)] {
            path.move(to: Self.point(30, angle - 0.07))
            path.addLine(to: Self.point(length, angle))
            path.addLine(to: Self.point(30, angle + 0.07))
            path.closeSubpath()
        }
        return Part(path: path, isFilled: true, width: 1, opacity: 1)
    }

    /// The part as wide faint lines, which look like a glow and cost no blur, and as one thin line.
    private func layers(of part: Part) -> [(Ink, CALayer)] {
        [(glow, [(9.0, 0.10), (5, 0.22), (2.4, 0.75)]), (core, [(0, 1)])].map { ink, lines in
            let layer = CALayer()
            layer.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
            layer.opacity = part.opacity
            for (extra, alpha) in lines {
                let line = CAShapeLayer()
                line.frame = layer.bounds
                line.path = part.path
                line.fillColor = ink === core && part.isFilled ? .white : nil
                line.strokeColor = NSColor.white.withAlphaComponent(alpha).cgColor
                line.lineWidth = part.width + extra
                line.lineJoin = .round
                line.contentsScale = 2 * CGFloat(max(1, effect.size))
                layer.addSublayer(line)
            }
            return (ink, layer)
        }
    }

    private static func circle(_ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private static func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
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
