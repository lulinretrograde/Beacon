import AppKit
import BeaconCore
import UniformTypeIdentifiers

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

    func icon(for entry: Entry) -> CGImage? {
        let key = Self.key(entry)
        lock.lock()
        if let hit = images[key] { lock.unlock(); return hit }
        let px = pixels
        lock.unlock()
        guard let image = Self.render(entry, px) else { return nil }
        store(image, key, px)
        return image
    }

    /// Renders icons in the background so the first open is already warm.
    func preload(_ apps: [AppItem]) {
        queue.async { [self] in
            for entry in apps.map(Entry.app) {
                let key = Self.key(entry)
                lock.lock()
                let px = pixels, done = images[key] != nil
                lock.unlock()
                guard !done, let image = Self.render(entry, px) else { continue }
                store(image, key, px)
            }
        }
    }

    private func store(_ image: CGImage, _ key: String, _ px: Int) {
        lock.lock(); defer { lock.unlock() }
        if px == pixels { images[key] = image }
    }

    /// Entries with the same symbol share its image, and settings that of their pane.
    private static func key(_ entry: Entry) -> String { entry.symbol.map { "symbol:" + $0 } ?? entry.iconPath ?? entry.id }

    private static func image(_ symbol: String) -> NSImage? {
        // A script's symbol comes from the config, and may not exist.
        (NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: nil))?
            .withSymbolConfiguration(.init(pointSize: 64, weight: .regular).applying(.init(paletteColors: [.systemGray])))
    }

    private static func bundleIcon(_ entry: Entry) -> NSImage? {
        if case .setting(let setting) = entry, let type = setting.iconType.flatMap({ UTType($0) }) {
            return NSWorkspace.shared.icon(for: type)
        }
        return entry.iconPath.map { NSWorkspace.shared.icon(forFile: $0) }
    }

    private static func render(_ entry: Entry, _ px: Int) -> CGImage? {
        guard px > 0, let icon = bundleIcon(entry) ?? entry.symbol.flatMap(image)
        else { return nil }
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
