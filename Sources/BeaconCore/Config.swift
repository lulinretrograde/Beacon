import Foundation

public struct ConfigError: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// A color from "#rrggbb" or "#rrggbbaa".
public struct RGBA: Equatable, Sendable {
    public var r, g, b, a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public init(hex: String) throws {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else {
            throw ConfigError("'\(hex)' is not a color like #rrggbb or #rrggbbaa")
        }
        let full = h.count == 6 ? (v << 8 | 0xFF) : v
        r = Double((full >> 24) & 0xFF) / 255
        g = Double((full >> 16) & 0xFF) / 255
        b = Double((full >> 8) & 0xFF) / 255
        a = Double(full & 0xFF) / 255
    }
}

public struct Config: Equatable, Sendable {
    public struct Dictation: Equatable, Sendable {
        /// nil turns dictation off.
        public var hotkey: KeyCombo?
        public var hold: Bool
        public var microphone: MicrophoneChoice
        public var live: Bool
        public var removeFillers: Bool
        public var vocabulary: Vocabulary
        public var digits: Bool
        public var trailingSpace: Bool
    }

    /// The time spell around the mouse pointer.
    public struct Effect: Equatable, Sendable {
        public var enabled: Bool
        /// While listening; the others follow the dictation.
        public var color: RGBA
        public var starting: RGBA
        public var transcribing: RGBA
        public var done: RGBA
        public var failed: RGBA
        public var size: Double
        public var speed: Double
        public var sparks: Bool
    }

    /// How Beacon's messages and windows look.
    public struct Appearance: Equatable, Sendable {
        public var font: String
        public var fontSize: Double
        public var background: RGBA
        public var foreground: RGBA
        public var selection: RGBA
        public var border: RGBA
        public var error: RGBA
        public var borderWidth: Double
        public var cornerRadius: Double
        public var glass: Bool
    }

    public var launchAtLogin: Bool
    public var dictation: Dictation
    public var effect: Effect
    public var appearance: Appearance

    /// Written to a new config file as-is, so every option is documented where it is changed.
    public static let defaultTOML = """
    # Beacon configuration. Leave a key out to use the default shown here.
    # Changes apply as soon as the file is saved.

    # Start Beacon when you log in (only for the installed Beacon.app).
    launch_at_login = true

    [dictation]
    # Press to start talking, press again to insert the text into the app you are in. Escape cancels.
    # Speech is turned into text on this Mac; the model (about 630 MB) is downloaded on first use.
    # "" turns dictation off.
    # macOS uses alt+cmd+space for "Show Finder search window"; turn that off in System Settings >
    # Keyboard > Keyboard Shortcuts > Spotlight, or choose another shortcut.
    hotkey = "alt+cmd+space"
    # Or hold the shortcut while you talk and let go to finish. false = only press and press again.
    # While keys like alt and cmd are held, Escape can't cancel; with a shortcut such as "f5" it can.
    hold = true
    # "builtin" = this Mac's own microphone, so that music in AirPods keeps its quality. "default" = the one
    # chosen in System Settings. For a better one that you plug in, use that or part of its name: "Yeti".
    microphone = "builtin"
    # Type each word as you speak. false = insert everything at once when you are done.
    live = true
    # Leave out words like "um". Edit the list with menu bar icon > Filler Words.
    remove_fillers = true
    # Names and terms to spell your way: ["SwiftUI", "GitHub"] turns "swift ui" and "git hub" into these.
    # Words that only sound like one of them are corrected too, unless they are real words. That takes
    # another model (about 100 MB), downloaded when you add the first one.
    vocabulary = []
    # Write numbers as digits, in English and German: 250 instead of "two hundred and fifty". They stay
    # words where digits would look odd, as in "no one" or "two thirds". false = as the model hears them.
    digits = true
    # End with a space, so that the next dictation can follow on directly.
    trailing_space = false

    # The time spell around the mouse pointer while you dictate.
    [effect]
    enabled = true
    # One neon color per stage. Each is drawn as a gradient with its neighbors on the color wheel.
    color = "#0dc761"                # listening
    color_starting = "#ff9d00"       # the microphone is being turned on; wait for the next color to speak
    color_transcribing = "#b026ff"   # the last words are worked out
    color_done = "#00d5ff"
    color_failed = "#ff2e4d"         # also when nothing was heard
    size = 1.0              # 0.5 = half as big, 2 = twice as big
    speed = 1.0             # how fast it turns
    sparks = true

    # Beacon's messages and windows.
    [appearance]
    font = "Menlo"          # empty = system font
    font_size = 16
    background = "#000000"
    foreground = "#d3c6aa"
    selection = "#4d4c43"
    border = "#343f44"
    error = "#e67e80"
    border_width = 1
    corner_radius = 12
    glass = false           # blur what is behind the window, tinted with background
    """

    private static let parsedDefaults = Result { try TOML.parse(defaultTOML) }

    public static var standard: Config { try! parse("") }

    /// Parses the user's TOML layered over the defaults.
    public static func parse(_ text: String) throws -> Config {
        let defaults = try parsedDefaults.get()
        let user: [String: TOMLValue]
        do { user = try TOML.parse(text) } catch let e as TOMLError { throw ConfigError(e.description) }
        try checkUnknownKeys(user, against: defaults)
        return try Config(TOMLValue.merge(defaults, user))
    }

    public static func load(from url: URL) throws -> Config {
        try parse(try String(contentsOf: url, encoding: .utf8))
    }

    /// A typo would otherwise be ignored silently.
    static func checkUnknownKeys(_ user: [String: TOMLValue], against defaults: [String: TOMLValue], prefix: String = "") throws {
        for (k, v) in user {
            guard let d = defaults[k] else { throw ConfigError("unknown setting '\(prefix)\(k)'") }
            if case .table(let ut) = v, case .table(let dt) = d {
                try checkUnknownKeys(ut, against: dt, prefix: "\(prefix)\(k).")
            }
        }
    }

    init(_ t: [String: TOMLValue]) throws {
        func get<T>(_ section: String?, _ key: String, _ cast: (TOMLValue) -> T?) throws -> T {
            let node = section.map { t[$0]?[key] } ?? t[key]
            let name = section.map { "\($0).\(key)" } ?? key
            guard let node else { throw ConfigError("missing '\(name)'") }
            guard let v = cast(node) else { throw ConfigError("'\(name)' has the wrong type") }
            return v
        }
        func strings(_ section: String, _ key: String) throws -> [String] {
            try get(section, key) { v -> [String]? in
                guard let a = v.array else { return nil }
                let s = a.compactMap(\.string)
                return s.count == a.count ? s : nil
            }
        }
        func num(_ key: String) throws -> Double { try get("appearance", key, \.double) }
        func color(_ section: String, _ key: String) throws -> RGBA { try RGBA(hex: try get(section, key, \.string)) }

        launchAtLogin = try get(nil, "launch_at_login", \.bool)
        let dictationKey = try get("dictation", "hotkey", \.string)
        dictation = Dictation(
            hotkey: dictationKey.isEmpty ? nil : try KeyCombo(parsing: dictationKey),
            hold: try get("dictation", "hold", \.bool),
            microphone: try MicrophoneChoice(try get("dictation", "microphone", \.string)),
            live: try get("dictation", "live", \.bool),
            removeFillers: try get("dictation", "remove_fillers", \.bool),
            vocabulary: Vocabulary(try strings("dictation", "vocabulary")),
            digits: try get("dictation", "digits", \.bool),
            trailingSpace: try get("dictation", "trailing_space", \.bool)
        )
        effect = Effect(
            enabled: try get("effect", "enabled", \.bool), color: try color("effect", "color"),
            starting: try color("effect", "color_starting"), transcribing: try color("effect", "color_transcribing"),
            done: try color("effect", "color_done"), failed: try color("effect", "color_failed"),
            size: try get("effect", "size", \.double), speed: try get("effect", "speed", \.double),
            sparks: try get("effect", "sparks", \.bool)
        )
        guard (0.25...4).contains(effect.size), (0.1...10).contains(effect.speed) else {
            throw ConfigError("'effect.size' goes from 0.25 to 4 and 'effect.speed' from 0.1 to 10")
        }
        appearance = Appearance(
            font: try get("appearance", "font", \.string), fontSize: try num("font_size"),
            background: try color("appearance", "background"), foreground: try color("appearance", "foreground"),
            selection: try color("appearance", "selection"), border: try color("appearance", "border"),
            error: try color("appearance", "error"), borderWidth: try num("border_width"),
            cornerRadius: try num("corner_radius"), glass: try get("appearance", "glass", \.bool)
        )
        guard appearance.fontSize >= 8 else { throw ConfigError("'appearance.font_size' is at least 8") }
    }
}

/// Where the config and state files live.
public enum ConfigLocation {
    public static var directory: URL {
        let env = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"]
        let base = (env?.isEmpty == false) ? URL(fileURLWithPath: env!)
            : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        return base.appendingPathComponent("beacon", isDirectory: true)
    }

    public static var file: URL { directory.appendingPathComponent("config.toml") }

    public static var fillerWordsFile: URL { directory.appendingPathComponent("filler-words.txt") }

    /// Creates the config with every default, documented, when there is none yet.
    @discardableResult
    public static func ensureExists() throws -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: file.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try (Config.defaultTOML + "\n").write(to: file, atomically: true, encoding: .utf8)
        }
        return file
    }
}
