import Foundation

/// A key plus modifiers, written like "cmd+space" or "ctrl+shift+k".
public struct KeyCombo: Hashable, Sendable, CustomStringConvertible {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let control = Modifiers(rawValue: 4)
        public static let shift = Modifiers(rawValue: 8)
    }

    public let key: String
    public let keyCode: UInt16
    public let modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = Self.codes.first { $0.value == keyCode }?.key ?? "key\(keyCode)"
    }

    public init(parsing text: String) throws {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, !last.isEmpty else { throw ConfigError("empty key in '\(text)'") }
        var mods: Modifiers = []
        for m in parts.dropLast() {
            switch m {
            case "cmd", "command", "⌘": mods.insert(.command)
            case "alt", "opt", "option", "⌥": mods.insert(.option)
            case "ctrl", "control", "⌃": mods.insert(.control)
            case "shift", "⇧": mods.insert(.shift)
            default: throw ConfigError("unknown modifier '\(m)' in '\(text)'")
            }
        }
        let name = Self.aliases[last] ?? last
        guard let code = Self.codes[name] else { throw ConfigError("unknown key '\(last)' in '\(text)'") }
        key = name
        keyCode = code
        modifiers = mods
    }

    public var description: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("ctrl") }
        if modifiers.contains(.option) { parts.append("alt") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("cmd") }
        parts.append(key)
        return parts.joined(separator: "+")
    }

    /// Glyphs for showing the combo on keycaps, modifiers first: ["⌘", "↩"].
    public var glyphs: [String] {
        var out: [String] = []
        if modifiers.contains(.control) { out.append("⌃") }
        if modifiers.contains(.option) { out.append("⌥") }
        if modifiers.contains(.shift) { out.append("⇧") }
        if modifiers.contains(.command) { out.append("⌘") }
        out.append(Self.keyGlyphs[key] ?? key.uppercased())
        return out
    }

    static let aliases: [String: String] = [
        "enter": "return", "esc": "escape", "backspace": "delete", "spacebar": "space",
    ]

    static let keyGlyphs: [String: String] = [
        "return": "↩", "escape": "⎋", "tab": "⇥", "space": "␣", "delete": "⌫",
        "up": "↑", "down": "↓", "left": "←", "right": "→",
        "pageup": "⇞", "pagedown": "⇟", "home": "↖", "end": "↘",
    ]

    /// macOS virtual key codes for the ANSI layout.
    static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51,
        "escape": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "pageup": 116, "pagedown": 121, "home": 115, "end": 119,
    ]
}
