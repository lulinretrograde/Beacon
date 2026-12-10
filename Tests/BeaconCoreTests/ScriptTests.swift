import Foundation
import Testing
@testable import BeaconCore

struct ScriptTests {
    private func error(_ toml: String) -> String? {
        do { _ = try Config.parse(toml); return nil } catch { return "\(error)" }
    }

    @Test func parses() throws {
        #expect(Config.standard.scripts.isEmpty)
        let scripts = try Config.parse("""
        [scripts.say]
        name = "Speak text"
        run = 'say -- "$1"'
        argument = "text to speak"
        symbol = "speaker"
        output = "show"
        confirm = true
        timeout = 2.5
        [scripts.date-2]
        run = "date"
        """).scripts
        #expect(scripts.map(\.id) == ["date-2", "say"])
        #expect(scripts[0].name == "date-2" && scripts[0].symbol == "terminal" && scripts[0].argument == nil)
        #expect(scripts[0].output == .none && !scripts[0].confirm && scripts[0].timeout == 30)
        #expect(scripts[1].name == "Speak text" && scripts[1].run == "say -- \"$1\"" && scripts[1].argument == "text to speak")
        #expect(scripts[1].symbol == "speaker" && scripts[1].output == .show && scripts[1].confirm && scripts[1].timeout == 2.5)
    }

    @Test func errorsNameTheScript() {
        #expect(error("[scripts.say]\nname = \"x\"") == "'scripts.say.run' is missing")
        #expect(error("[scripts.say]\nrun = \" \"") == "'scripts.say.run' is missing")
        #expect(error("[scripts.say]\nrun = 3") == "'scripts.say.run' has the wrong type")
        #expect(error("[scripts.say]\nrun = \"x\"\nrnu = 1") == "unknown setting 'scripts.say.rnu'")
        #expect(error("[scripts.say]\nrun = \"x\"\noutput = \"paste\"")?.contains("'scripts.say.output' is \"none\"") == true)
        #expect(error("[scripts.say]\nrun = \"x\"\ntimeout = 0")?.contains("scripts.say.timeout") == true)
        #expect(error("[scripts.\"my script\"]\nrun = \"x\"")?.contains("scripts.my script") == true)
        #expect(error("[scripts]\nsay = \"x\"")?.contains("'scripts.say' has the wrong type") == true)
        #expect(error("scripts = 1")?.contains("'scripts' has the wrong type") == true)
    }

    /// Without its "# ", the example in the default config has to work.
    @Test func theExampleIsValid() throws {
        let lines = Config.defaultTOML.components(separatedBy: "\n")
        let start = try #require(lines.firstIndex(of: "# [scripts.say]"))
        let example = lines[start...].prefix { $0 != "#" }.map { $0.dropFirst(2) }.joined(separator: "\n")
        let script = try #require(try Config.parse(example).scripts.first)
        #expect(script.name == "Speak text" && script.output == .none && !script.confirm && script.timeout == 30)
    }

    @Test func newSettingsStayOutOfScripts() throws {
        let old = """
        [dictation]
        live = false

        # my own
        [scripts.say] # dotted
        run = 'say "$1"'

        [scripts."other"]
        run = "date"
        """
        let new = try #require(ConfigUpdate.addingMissing(to: old))
        #expect(try Config.parse(new) == Config.parse(old))
        let added = try #require(new.range(of: "remove_fillers = true")?.lowerBound)
        #expect(added < new.range(of: "# my own\n[scripts.say]")!.lowerBound)
        #expect(ConfigUpdate.addingMissing(to: new) == nil)
    }

    @Test func theExampleIsNoSettingsComment() throws {
        let new = try #require(ConfigUpdate.addingMissing(to: "[search]\nmax_depth = 1"))
        #expect(new.contains("[dictation]") && !new.contains("scripts.say"))
    }
}

struct ScriptRunnerTests {
    let runner = ScriptRunner()

    @Test(arguments: ["it's \"quoted\"", "$(echo no) `echo no`", "a; echo no", "two\nlines", "👩‍👩‍👧 grüße", "-n", "\\n $HOME *"])
    func theArgumentArrivesUnchanged(_ text: String) async throws {
        #expect(try await runner.run(#"printf '%s' "$1""#, argument: text) == text)
    }

    @Test func dropsTheLastLineBreakOnly() async throws {
        #expect(try await runner.run("echo; echo a; echo") == "\na\n")
        #expect(try await runner.run("true") == "")
    }

    @Test func startsInTheHomeFolderWithoutInput() async throws {
        #expect(try await runner.run("pwd; cat") == FileManager.default.homeDirectoryForCurrentUser.path)
    }

    @Test func reportsExitCodeAndStderr() async {
        await #expect(throws: ScriptError.failed(code: 3, message: "went wrong")) { try await runner.run("echo out; echo went wrong >&2; exit 3") }
        await #expect(throws: ScriptError.killed(signal: 9, message: "")) { try await runner.run("kill -9 $$") }
    }

    @Test func theTimeoutEndsTheWholeGroup() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("beacon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let start = Date()
        // The child ignores the polite signal.
        await #expect(throws: ScriptError.timedOut(seconds: 0.5)) {
            try await runner.run(#"/bin/sh -c 'trap "" TERM; echo $$ > "$1"; while :; do sleep 0.1; done' sh "$1" & wait"#, argument: file.path, timeout: 0.5)
        }
        #expect(Date().timeIntervalSince(start) < 8)
        let child = try #require(pid_t(String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .newlines)))
        // It is gone once launchd has reaped it.
        for _ in 0..<50 where kill(child, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(child, 0) != 0)
    }

    @Test func aLotOfOutputDoesNotBlock() async throws {
        let text = try await runner.run("yes ä | head -c 5000000; yes | head -c 5000000 >&2", timeout: 20)
        #expect(text.utf8.count <= 1 << 20 && text.utf8.count > (1 << 20) - 4)
        #expect(!text.contains("\u{FFFD}"))
    }

    @Test func doesNotWaitForTheBackground() async throws {
        _ = await runner.path()
        let start = Date()
        #expect(try await runner.run("sleep 5 & echo done") == "done")
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func findsThePath() async {
        let path = await runner.path()
        #expect(path.split(separator: ":").contains("/usr/bin"))
    }
}
