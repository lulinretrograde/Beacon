import AppKit

/// Beacon's sign in the menu bar: a star that shines through a ring, like the one around the pointer
/// while you dictate. macOS colors it to fit the menu bar.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            for quarter in 0..<4 {
                let start = CGFloat(quarter) * 90
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: 7.4, startAngle: start + 18, endAngle: start + 72)
                arc.lineWidth = 1.4
                arc.lineCapStyle = .round
                arc.stroke()
            }
            let star = NSBezierPath()
            star.move(to: point(8.4, 0))
            for angle in stride(from: CGFloat(90), through: 360, by: 90) {
                let waist = point(1.7, angle - 45)
                star.curve(to: point(8.4, angle), controlPoint1: waist, controlPoint2: waist)
            }
            star.close()
            star.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Beacon"
        return image
    }()

    private static let center = NSPoint(x: 9, y: 9)

    private static func point(_ radius: CGFloat, _ degrees: CGFloat) -> NSPoint {
        NSPoint(x: center.x + radius * cos(degrees * .pi / 180), y: center.y + radius * sin(degrees * .pi / 180))
    }
}
