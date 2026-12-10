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
    public struct Search: Equatable, Sendable {
        public var paths: [String]
        public var maxDepth: Int
        public var rankByUsage: Bool
        public var exclude: [String]
        public var commands: Bool
        public var calculator: Bool
    }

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
        /// How many dictations to keep.
        public var history: Int
        public var pasteLast: KeyCombo?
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

    public enum OpenOn: String, Sendable, CaseIterable { case mouse, main }

    public struct Appearance: Equatable, Sendable {
        public var width: Double
        public var height: Double
        public var topOffset: Double
        public var rowHeight: Double
        public var padding: Double
        public var font: String
        public var fontSize: Double
        public var background: RGBA
        public var foreground: RGBA
        public var dimmed: RGBA
        public var accent: RGBA
        public var selection: RGBA
        public var border: RGBA
        public var error: RGBA
        public var borderWidth: Double
        public var cornerRadius: Double
        public var glass: Bool
        public var showIcons: Bool
        public var footer: Bool
        public var placeholder: String
    }

    public struct Keybinds: Equatable, Sendable {
        public var next: [KeyCombo]
        public var previous: [KeyCombo]
        public var launch: [KeyCombo]
        public var reveal: [KeyCombo]
        public var quit: [KeyCombo]
        public var restart: [KeyCombo]
        public var close: [KeyCombo]
        public var pageDown: [KeyCombo]
        public var pageUp: [KeyCombo]
        public var config: [KeyCombo]
    }

    public var hotkey: KeyCombo
    public var launchAtLogin: Bool
    public var closeOnFocusLoss: Bool
    public var showMenuBarIcon: Bool
    public var openOn: OpenOn
    public var search: Search
    public var scripts: [Script]
    public var appHotKeys: [AppHotKey]
    public var dictation: Dictation
    public var effect: Effect
    public var appearance: Appearance
    public var keybinds: Keybinds

    /// Written to a new config file as-is, so every option is documented where it is changed.
    public static let defaultTOML = """
    # Beacon configuration. Leave a key out to use the default shown here.
    # Changes apply as soon as the file is saved.

    # Global shortcut that shows and hides Beacon. To use cmd+space, first turn off
    # "Show Spotlight search" in System Settings > Keyboard > Keyboard Shortcuts > Spotlight.
    hotkey = "cmd+space"

    # Start Beacon when you log in (only for the installed Beacon.app).
    launch_at_login = true
    # Hide Beacon when you click another window or app.
    close_on_focus_loss = true
    # Show the icon in the menu bar. Without it, type "beacon" in Beacon to find its commands.
    show_menu_bar_icon = true
    # The screen Beacon opens on: "mouse" = the one with the mouse pointer, "main" = the one with the active window.
    open_on = "mouse"

    [search]
    # Folders scanned for apps; a path may also be a single app. "~" is your home folder.
    paths = [
      "/Applications",
      "/System/Applications",
      "/System/Applications/Utilities",
      "/System/Library/CoreServices/Applications",
      "/System/Library/CoreServices/Finder.app",
      "~/Applications",
    ]
    # How many folder levels below each path to look into.
    max_depth = 2
    # List often and recently opened apps first.
    rank_by_usage = true
    # Apps to leave out, by name: ["Chess", "Stickies"]
    exclude = []
    # Also find Beacon's own commands, such as "Beacon Filler Words" and "Quit Beacon".
    commands = true
    # Work out what is typed, such as 12*3.5 or (2+3)^2. Return copies the result.
    calculator = true

    # Your own commands. Each is a table like this one, with an id of your choice after the dot:
    #
    # [scripts.say]
    # name = "Speak text"         # what Beacon lists; otherwise the id
    # run = 'say -- "$1"'         # a shell command (zsh); the text you type is "$1"
    # argument = "text to speak"  # ask for text first, with this placeholder
    # symbol = "terminal"         # an SF Symbol
    # output = "none"             # or "copy", "insert" (into the app in front) or "show" (as a list)
    # confirm = false             # ask before running
    # timeout = 30                # seconds until it is stopped
    #
    # They run with your rights, so only add commands you understand.

    # Shortcuts that open an app from anywhere, or bring it to the front. The name is the one Beacon
    # lists; a full path works too.
    [hotkeys]
    # "Safari" = "alt+s"

    [dictation]
    # Press to start talking, press again to insert the text: into Beacon's search field when it is
    # open, otherwise into the app you are in. Escape cancels. Speech is turned into text on this Mac;
    # the model (about 630 MB) is downloaded on first use. "" turns dictation off.
    # macOS uses alt+cmd+space for "Show Finder search window"; turn that off next to the Spotlight shortcut.
    hotkey = "alt+cmd+space"
    # Or hold the shortcut while you talk and let go to finish. false = only press and press again.
    # While keys like alt and cmd are held, Escape can't cancel; with a shortcut such as "f5" it can.
    hold = true
    # "builtin" = this Mac's own microphone, so that music in AirPods keeps its quality. "default" = the one
    # chosen in System Settings. For a better one that you plug in, use that or part of its name: "Yeti".
    microphone = "builtin"
    # Type each word as you speak. false = insert everything at once when you are done.
    live = true
    # Leave out words like "um". Edit the list with the command "Beacon Filler Words".
    remove_fillers = true
    # Names and terms to spell your way: ["SwiftUI", "Raymarch"] turns "swift ui" and "ray march" into these.
    # Words that only sound like one of them are corrected too, unless they are real words. That takes
    # another model (about 100 MB), downloaded when you add the first one.
    vocabulary = []
    # Write numbers as digits, in English and German: 250 instead of "two hundred and fifty". They stay
    # words where digits would look odd, as in "no one" or "two thirds". false = as the model hears them.
    digits = true
    # End with a space, so that the next dictation can follow on directly.
    trailing_space = false
    # How many dictations to keep, encrypted and only on this Mac. 0 = keep none and delete what was kept.
    # Until you set a password with the command "Set History Password", they are only kept until Beacon quits.
    history = 100
    # A shortcut that inserts the last dictation again, such as "ctrl+alt+v". "" = none; the command
    # "Paste Last Dictation" does the same.
    paste_last = ""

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

    [appearance]
    # Raycast's default window: 750x474, centered, its top edge top_offset points below the screen top.
    width = 750
    height = 474
    top_offset = 137
    row_height = 34
    padding = 8
    font = "Menlo"          # empty = system font
    font_size = 16
    background = "#000000"
    foreground = "#d3c6aa"
    dimmed = "#859289"
    accent = "#a7c080"      # kind label of apps that are running
    selection = "#4d4c43"
    border = "#343f44"
    error = "#e67e80"
    border_width = 1
    corner_radius = 12
    glass = false           # blur what is behind the window, tinted with background
    show_icons = true
    footer = true
    placeholder = "search apps"

    # Keys inside Beacon. Each takes a list of combos.
    [keybinds]
    next = ["down", "ctrl+n", "tab"]
    previous = ["up", "ctrl+p", "shift+tab"]
    launch = ["return"]
    reveal = ["cmd+return"]   # show the app in Finder
    quit = ["cmd+q"]          # quit the selected app
    restart = ["cmd+r"]       # quit it and open it again
    close = ["escape"]
    page_down = ["pagedown"]
    page_up = ["pageup"]
    config = ["cmd+,"]        # edit this file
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
            // The names in these are the user's own; `Script` and `AppHotKey` check what is inside.
            if prefix.isEmpty, k == "scripts" || k == "hotkeys" { continue }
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
        func combos(_ key: String) throws -> [KeyCombo] { try strings("keybinds", key).map(KeyCombo.init(parsing:)) }
        func num(_ key: String) throws -> Double { try get("appearance", key, \.double) }
        func color(_ key: String) throws -> RGBA { try RGBA(hex: try get("appearance", key, \.string)) }
        func flag(_ key: String) throws -> Bool { try get("appearance", key, \.bool) }

        hotkey = try KeyCombo(parsing: try get(nil, "hotkey", \.string))
        launchAtLogin = try get(nil, "launch_at_login", \.bool)
        closeOnFocusLoss = try get(nil, "close_on_focus_loss", \.bool)
        showMenuBarIcon = try get(nil, "show_menu_bar_icon", \.bool)
        let screen = try get(nil, "open_on", \.string)
        guard let openOn = OpenOn(rawValue: screen) else { throw ConfigError("'open_on' is \"mouse\" or \"main\", not \"\(screen)\"") }
        self.openOn = openOn
        search = Search(
            paths: try strings("search", "paths"),
            maxDepth: try get("search", "max_depth", \.int),
            rankByUsage: try get("search", "rank_by_usage", \.bool),
            exclude: try strings("search", "exclude"),
            commands: try get("search", "commands", \.bool),
            calculator: try get("search", "calculator", \.bool)
        )
        scripts = try Script.all(in: t["scripts"])
        let dictationKey = try get("dictation", "hotkey", \.string)
        let pasteKey = try get("dictation", "paste_last", \.string)
        dictation = Dictation(
            hotkey: dictationKey.isEmpty ? nil : try KeyCombo(parsing: dictationKey),
            hold: try get("dictation", "hold", \.bool),
            microphone: try MicrophoneChoice(try get("dictation", "microphone", \.string)),
            live: try get("dictation", "live", \.bool),
            removeFillers: try get("dictation", "remove_fillers", \.bool),
            vocabulary: Vocabulary(try strings("dictation", "vocabulary")),
            digits: try get("dictation", "digits", \.bool),
            trailingSpace: try get("dictation", "trailing_space", \.bool),
            history: try get("dictation", "history", \.int),
            pasteLast: pasteKey.isEmpty ? nil : try KeyCombo(parsing: pasteKey)
        )
        guard (0...10_000).contains(dictation.history) else { throw ConfigError("'dictation.history' goes from 0 to 10000") }
        appHotKeys = try AppHotKey.all(in: t["hotkeys"], taken: ["hotkey": hotkey, "dictation.hotkey": dictation.hotkey,
                                                                  "dictation.paste_last": dictation.pasteLast])
        func effectColor(_ key: String) throws -> RGBA { try RGBA(hex: try get("effect", key, \.string)) }
        effect = Effect(
            enabled: try get("effect", "enabled", \.bool), color: try effectColor("color"),
            starting: try effectColor("color_starting"), transcribing: try effectColor("color_transcribing"),
            done: try effectColor("color_done"), failed: try effectColor("color_failed"),
            size: try get("effect", "size", \.double), speed: try get("effect", "speed", \.double),
            sparks: try get("effect", "sparks", \.bool)
        )
        guard (0.25...4).contains(effect.size), (0.1...10).contains(effect.speed) else {
            throw ConfigError("'effect.size' goes from 0.25 to 4 and 'effect.speed' from 0.1 to 10")
        }
        appearance = Appearance(
            width: try num("width"), height: try num("height"), topOffset: try num("top_offset"),
            rowHeight: try num("row_height"), padding: try num("padding"),
            font: try get("appearance", "font", \.string), fontSize: try num("font_size"),
            background: try color("background"), foreground: try color("foreground"),
            dimmed: try color("dimmed"), accent: try color("accent"), selection: try color("selection"),
            border: try color("border"), error: try color("error"), borderWidth: try num("border_width"),
            cornerRadius: try num("corner_radius"), glass: try flag("glass"),
            showIcons: try flag("show_icons"), footer: try flag("footer"),
            placeholder: try get("appearance", "placeholder", \.string)
        )
        keybinds = Keybinds(
            next: try combos("next"), previous: try combos("previous"), launch: try combos("launch"),
            reveal: try combos("reveal"), quit: try combos("quit"), restart: try combos("restart"), close: try combos("close"),
            pageDown: try combos("page_down"), pageUp: try combos("page_up"), config: try combos("config")
        )
        let a = appearance
        guard a.width >= 300, a.height >= 150, a.rowHeight >= 16, a.fontSize >= 8, search.maxDepth >= 0 else {
            throw ConfigError("appearance sizes are too small (width >= 300, height >= 150, row_height >= 16, font_size >= 8)")
        }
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

    public static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Beacon", isDirectory: true)
    }

    public static var usageFile: URL { supportDirectory.appendingPathComponent("usage.json") }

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
