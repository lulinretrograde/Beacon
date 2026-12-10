import AppKit

/// App icons rendered once at row size and kept as bitmaps, so scrolling never decodes an .icns.
final class IconCache: @unchecked Sendable {
    private var images: [String: CGImage] = [:]
    private var pixels = 0
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "beacon.icons", qos: .userInitiated)

    /// Drops everything when the size changes (zoom, config, a display with another scale).
    func setPixelSize(_ px: Int) {
        lock.lock(); defer { lock.unlock() }
        guard px != pixels else { return }
        pixels = px
        images.removeAll()
    }

    func icon(for path: String) -> CGImage? {
        lock.lock()
        if let hit = images[path] { lock.unlock(); return hit }
        let px = pixels
        lock.unlock()
        guard let image = Self.render(path, px) else { return nil }
        store(image, path, px)
        return image
    }

    /// Renders icons in the background so the first open is already warm.
    func preload(_ paths: [String]) {
        queue.async { [self] in
            for path in paths {
                lock.lock()
                let px = pixels, done = images[path] != nil
                lock.unlock()
                guard !done, let image = Self.render(path, px) else { continue }
                store(image, path, px)
            }
        }
    }

    private func store(_ image: CGImage, _ path: String, _ px: Int) {
        lock.lock(); defer { lock.unlock() }
        if px == pixels { images[path] = image }
    }

    private static func symbol(_ command: Command) -> NSImage? {
        NSImage(systemSymbolName: command.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 64, weight: .regular).applying(.init(paletteColors: [.systemGray])))
    }

    private static func render(_ path: String, _ px: Int) -> CGImage? {
        guard px > 0 else { return nil }
        let icon = Command(path: path).flatMap(symbol) ?? NSWorkspace.shared.icon(forFile: path)
        guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        var rect = NSRect(x: 0, y: 0, width: px, height: px)
        if icon.size.width != icon.size.height { // symbols have shapes of their own
            let scale = CGFloat(px) / max(icon.size.width, icon.size.height)
            rect = rect.insetBy(dx: (rect.width - icon.size.width * scale) / 2, dy: (rect.height - icon.size.height * scale) / 2)
        }
        icon.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.current = previous
        return ctx.makeImage()
    }
}
