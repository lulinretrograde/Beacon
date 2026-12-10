import Testing
@testable import BeaconCore

struct ConfigTests {
    @Test func defaultsParse() throws {
        let c = Config.standard
        #expect(c.hotkey.description == "cmd+space")
        #expect(c.appearance.width == 750)
        #expect(c.appearance.background == RGBA(r: 0, g: 0, b: 0))
        #expect(c.keybinds.next.count == 3)
    }

    @Test func userOverridesMergeOverDefaults() throws {
        let c = try Config.parse("""
        hotkey = "alt+space"
        [appearance]
        width = 900   # wider
        accent = "#ff000080"
        """)
        #expect(c.hotkey.description == "alt+space")
        #expect(c.appearance.width == 900)
        #expect(c.appearance.height == 474)
        #expect(c.appearance.accent.a > 0.49 && c.appearance.accent.a < 0.51)
    }

    @Test func dictationHotkey() throws {
        #expect(Config.standard.dictation.hotkey?.description == "alt+cmd+space")
        #expect(try Config.parse("[dictation]\nhotkey = \"f5\"").dictation.hotkey?.description == "f5")
        #expect(try Config.parse("[dictation]\nhotkey = \"\"").dictation.hotkey == nil)
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nhotkey = \"hyper+x\"") }
    }

    @Test func holdToTalk() throws {
        #expect(Config.standard.dictation.hold)
        #expect(try !Config.parse("[dictation]\nhold = false").dictation.hold)
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nhold = \"yes\"") }
    }

    @Test func microphone() throws {
        #expect(Config.standard.dictation.microphone == .builtIn)
        #expect(try Config.parse("[dictation]\nmicrophone = \"Yeti\"").dictation.microphone == .named("Yeti"))
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nmicrophone = \"\"") }
    }

    @Test func vocabulary() throws {
        #expect(Config.standard.dictation.vocabulary.words == [])
        #expect(try Config.parse("[dictation]\nvocabulary = [\"SwiftUI\", \" \", \"Raymarch\"]").dictation.vocabulary.words == ["SwiftUI", "Raymarch"])
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nvocabulary = [1]") }
    }

    @Test func effectColors() throws {
        let c = try Config.parse("[effect]\ncolor_transcribing = \"#ff0000\"").effect
        #expect(c.transcribing == RGBA(r: 1, g: 0, b: 0))
        #expect(c.done == Config.standard.effect.done)
        #expect(throws: ConfigError.self) { try Config.parse("[effect]\ncolor_done = \"blue\"") }
    }

    @Test func history() throws {
        #expect(Config.standard.dictation.history == 100)
        #expect(Config.standard.dictation.pasteLast == nil)
        let c = try Config.parse("[dictation]\nhistory = 0\npaste_last = \"ctrl+alt+v\"")
        #expect(c.dictation.history == 0)
        #expect(c.dictation.pasteLast?.description == "ctrl+alt+v")
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nhistory = -1") }
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\npaste_last = \"v+\"") }
    }

    @Test func newSettings() throws {
        let c = try Config.parse("show_menu_bar_icon = false\nopen_on = \"main\"\n[effect]\nsize = 2\ncolor = \"#ff8800\"")
        #expect(!c.showMenuBarIcon)
        #expect(c.openOn == .main)
        #expect(c.effect.size == 2)
        #expect(throws: ConfigError.self) { try Config.parse("open_on = \"left\"") }
        #expect(throws: ConfigError.self) { try Config.parse("[effect]\nsize = 50") }
    }

    @Test func unknownKeyIsAnError() {
        #expect(throws: ConfigError.self) { try Config.parse("[appearance]\nwidht = 900") }
    }

    @Test func wrongTypeIsAnError() {
        #expect(throws: ConfigError.self) { try Config.parse("[appearance]\nwidth = \"wide\"") }
    }

    @Test func badColorIsAnError() {
        #expect(throws: ConfigError.self) { try Config.parse("[appearance]\nbackground = \"black\"") }
    }

    @Test func syntaxErrorNamesTheLine() {
        do {
            _ = try Config.parse("hotkey = \"cmd+space\"\n\nwidth = ")
            Issue.record("expected an error")
        } catch {
            #expect("\(error)".contains("line 3"))
        }
    }
}

struct ConfigUpdateTests {
    private let old = """
    # mine
    hotkey = "alt+space"

    [search]
    paths = [
      "/Applications",
    ]

    # looks
    [appearance]
    width = 900 # wide
    """

    @Test func addsWhatIsMissingWhereItBelongs() throws {
        let new = try #require(ConfigUpdate.addingMissing(to: old))
        #expect(try Config.parse(new) == Config.parse(old))
        for line in old.split(separator: "\n") { #expect(new.contains(line)) }
        let order = ["show_menu_bar_icon", "[search]", "exclude", "# looks\n[appearance]", "corner_radius", "[dictation]", "live = true"]
        let places = order.map { new.range(of: $0)?.lowerBound }
        #expect(!places.contains(nil))
        #expect(places.compactMap { $0 } == places.compactMap { $0 }.sorted())
        #expect(ConfigUpdate.addingMissing(to: new) == nil)
    }

    @Test func removedSettingsStayAway() {
        #expect(ConfigUpdate.addingMissing(to: old, known: Set(ConfigUpdate.allSettings)) == nil)
        let one = ConfigUpdate.addingMissing(to: old, known: Set(ConfigUpdate.allSettings).subtracting(["dictation.live"]))
        #expect(one?.contains("live = true") == true)
        #expect(one?.contains("remove_fillers") == false)
    }

    @Test func leavesCompleteAndBrokenFilesAlone() {
        #expect(ConfigUpdate.addingMissing(to: Config.defaultTOML) == nil)
        #expect(ConfigUpdate.addingMissing(to: "hotkey = ") == nil)
    }

    @Test func worksOnAnEmptyFile() throws {
        let new = try #require(ConfigUpdate.addingMissing(to: ""))
        #expect(try Config.parse(new) == .standard)
    }
}

struct TOMLTests {
    @Test func parsesValues() throws {
        let t = try TOML.parse("""
        # comment
        a = "x\\ty"
        b = 'raw\\n'
        c = 42
        d = 1.5
        e = true
        f = [1, 2,
             3, # trailing comment
        ]
        [s.t]
        g = -7
        """)
        #expect(t["a"] == .string("x\ty"))
        #expect(t["b"] == .string("raw\\n"))
        #expect(t["c"] == .integer(42))
        #expect(t["d"] == .float(1.5))
        #expect(t["e"] == .bool(true))
        #expect(t["f"] == .array([.integer(1), .integer(2), .integer(3)]))
        #expect(t["s"]?["t"]?["g"] == .integer(-7))
    }

    @Test func duplicateKeyFails() {
        #expect(throws: TOMLError.self) { try TOML.parse("a = 1\na = 2") }
    }
}

struct KeyComboTests {
    @Test func parses() throws {
        let k = try KeyCombo(parsing: "Cmd+Shift+K")
        #expect(k.keyCode == 40)
        #expect(k.modifiers == [.command, .shift])
        #expect(k.glyphs == ["⇧", "⌘", "K"])
    }

    @Test func aliases() throws {
        #expect(try KeyCombo(parsing: "esc").keyCode == 53)
        #expect(try KeyCombo(parsing: "cmd+enter").glyphs == ["⌘", "↩"])
    }

    @Test func unknownKeyFails() {
        #expect(throws: ConfigError.self) { try KeyCombo(parsing: "hyper+x") }
        #expect(throws: ConfigError.self) { try KeyCombo(parsing: "cmd+") }
    }
}
