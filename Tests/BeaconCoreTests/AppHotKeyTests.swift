import Foundation
import Testing
@testable import BeaconCore

struct AppHotKeyTests {
    private func error(_ toml: String) -> String? {
        do { _ = try Config.parse(toml); return nil } catch { return "\(error)" }
    }

    @Test func parses() throws {
        #expect(Config.standard.appHotKeys.isEmpty)
        let keys = try Config.parse("[hotkeys]\n\"Safari\" = \"alt+s\"\nNotes = \"f6\"").appHotKeys
        #expect(keys.map(\.app) == ["Notes", "Safari"])
        #expect(keys.map(\.combo.description) == ["f6", "alt+s"])
    }

    @Test func reportsWrongOnes() {
        #expect(error("[hotkeys]\nSafari = \"hyper+s\"")?.contains("hotkeys.Safari") == true)
        #expect(error("[hotkeys]\nSafari = 3") == "'hotkeys.Safari' has the wrong type")
        #expect(error("[hotkeys]\nSafari = \"shift+s\"")?.contains("needs cmd, alt or ctrl") == true)
        #expect(error("[hotkeys]\nSafari = \"f\"")?.contains("needs cmd, alt or ctrl") == true)
        #expect(error("[hotkeys]\nNotes = \"alt+s\"\nSafari = \"opt+S\"") == "alt+s is set twice: 'hotkeys.Notes' and 'hotkeys.Safari'")
        #expect(error("[hotkeys]\nSafari = \"cmd+space\"")?.contains("'hotkey' and") == true)
        #expect(error("[hotkeys]\nSafari = \"alt+cmd+space\"")?.contains("'dictation.hotkey' and") == true)
        #expect(error("[dictation]\nhotkey = \"\"\n[hotkeys]\nSafari = \"alt+cmd+space\"") == nil)
    }

    @Test func findsTheApp() throws {
        let safari = AppItem(name: "Safari", path: "/Applications/Safari.app")
        func find(_ name: String) throws -> AppItem? {
            try Config.parse("[hotkeys]\n\"\(name)\" = \"alt+s\"").appHotKeys[0].find(in: [safari])
        }
        #expect(try find("safari") == safari)
        #expect(try find("/Applications/Safari.app") == safari)
        #expect(try find("/System/Library/CoreServices/Finder.app")?.name == "Finder")
        #expect(try find("/nowhere/Safari.app") == nil)
        #expect(try find("Saf") == nil)
    }

    @Test func configUpdateLeavesThemAlone() throws {
        let old = "[hotkeys]\n\"Safari\" = \"alt+s\" # mine\n\n[search]\nmax_depth = 1"
        let new = try #require(ConfigUpdate.addingMissing(to: old))
        #expect(new.contains("[hotkeys]\n\"Safari\" = \"alt+s\" # mine\n\n[search]"))
        #expect(try Config.parse(new) == Config.parse(old))
    }
}
