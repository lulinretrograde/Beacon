import Foundation
import Testing
@testable import BeaconCore

struct EntryTests {
    let safari = Entry.app(AppItem(name: "Safari", path: "/Applications/Safari.app"))
    let notes = Entry.app(AppItem(name: "Notes", path: "/System/Applications/Notes.app"))
    let quit = Entry.command(id: "beacon-command:Quit Beacon", name: "Quit Beacon")


    var script: Script { get throws { try Config.parse("[scripts.say]\nrun = \"x\"").scripts[0] } }

    @Test func idsAreTheOnesUsageWasSavedUnder() {
        #expect(safari.id == "/Applications/Safari.app")
        #expect(quit.id == "beacon-command:Quit Beacon")
        #expect(safari.isApp && !quit.isApp)
    }

    @Test func kindsHasEveryLabel() throws {
        let script = try script
        #expect(Entry.script(script).id == "beacon-script:say")
        for entry in [safari, quit, .script(script), .confirm(script), .result("42"), .setting(SettingItem(name: "Sound", paneID: "x"))] { #expect(Entry.kinds.contains(entry.kind)) }
    }

    @Test func anOldUsageFileStillRanks() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("usage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let now = ISO8601DateFormatter().string(from: Date())
        try Data("""
        {"entries":{"/System/Applications/Notes.app":{"score":3,"updated":"\(now)"},
        "beacon-command:Quit Beacon":{"score":1,"updated":"\(now)"}}}
        """.utf8).write(to: file)
        let usage = UsageRanker.load(from: file)
        #expect(usage.ordered([safari, quit, notes], key: \.id) == [notes, quit, safari])
    }
}
