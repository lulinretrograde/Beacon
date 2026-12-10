import Foundation

/// A system-wide shortcut that opens an app, from `[hotkeys]` in the config.
public struct AppHotKey: Equatable, Sendable {
    /// The name Beacon lists, without regard to case, or a full path.
    public var app: String
    public var combo: KeyCombo

    /// Every shortcut in the `hotkeys` table, by name. `taken` are the ones Beacon uses itself.
    static func all(in table: TOMLValue?, taken: [String: KeyCombo?]) throws -> [AppHotKey] {
        guard let table else { return [] }
        guard let entries = table.table else { throw ConfigError("'hotkeys' has the wrong type: write [hotkeys]") }
        var used: [KeyCombo: String] = [:]
        for (name, combo) in taken { if let combo { used[combo] = name } }
        return try entries.sorted { $0.key < $1.key }.map { app, value in
            guard let text = value.string else { throw ConfigError("'hotkeys.\(app)' has the wrong type") }
            let combo: KeyCombo
            do { combo = try KeyCombo(parsing: text) } catch { throw ConfigError("'hotkeys.\(app)': \(error)") }
            // It is taken from every app, so a plain letter could no longer be typed.
            let isFunctionKey = combo.key.count > 1 && combo.key.hasPrefix("f")
            guard isFunctionKey || !combo.modifiers.isDisjoint(with: [.command, .option, .control]) else {
                throw ConfigError("'hotkeys.\(app)': \(combo) needs cmd, alt or ctrl")
            }
            if let other = used.updateValue("hotkeys.\(app)", forKey: combo) {
                throw ConfigError("\(combo) is set twice: '\(other)' and 'hotkeys.\(app)'")
            }
            return AppHotKey(app: app, combo: combo)
        }
    }

    /// The app it opens; nil when Beacon doesn't list it and there is none at its path.
    public func find(in apps: [AppItem]) -> AppItem? {
        guard app.hasPrefix("/") || app.hasPrefix("~") else { return apps.first { $0.name.lowercased() == app.lowercased() } }
        let url = URL(fileURLWithPath: (app as NSString).expandingTildeInPath)
        if let listed = apps.first(where: { $0.path == url.path }) { return listed }
        guard url.pathExtension == "app", FileManager.default.fileExists(atPath: url.path) else { return nil }
        return AppItem(name: url.deletingPathExtension().lastPathComponent, path: url.path)
    }
}
