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
        #expect(Config.standard.dictation.hotkey?.description == "alt+shift+space")
        #expect(try Config.parse("[dictation]\nhotkey = \"f5\"").dictation.hotkey?.description == "f5")
        #expect(try Config.parse("[dictation]\nhotkey = \"\"").dictation.hotkey == nil)
        #expect(throws: ConfigError.self) { try Config.parse("[dictation]\nhotkey = \"hyper+x\"") }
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
