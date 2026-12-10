import Foundation
import Testing
@testable import BeaconCore

/// Each test has a folder of its own.
final class DictationHistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("beacon-\(UUID().uuidString)")
    private var file: URL { folder.appendingPathComponent("dictations.jsonl") }
    private var keyFile: URL { folder.appendingPathComponent("history-key.json") }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func open(limit: Int = 100) -> DictationHistory { DictationHistory(folder: folder, limit: limit) }

    /// With the password "geheim" and few rounds, to be quick.
    private func ready(limit: Int = 100) throws -> DictationHistory {
        let history = open(limit: limit)
        let (key, privateKey) = try HistoryKey.make(password: "geheim", rounds: 10)
        try history.use(key, privateKey)
        return history
    }

    private func unlocked() throws -> DictationHistory {
        let history = open()
        history.unlock(try #require(history.lockedKey).unlock(with: "geheim"))
        return history
    }

    private func texts(_ history: DictationHistory) -> [String] { history.entries.map(\.text) }

    private func mode(_ url: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }

    @Test func writeLockUnlockRead() throws {
        let history = try ready()
        let entry = DictationEntry("Zeile eins\nZeile \"zwei\" 👩‍👩‍👧 äöü", seconds: 4.5, date: Date(timeIntervalSince1970: 1_800_000_000))
        try history.add(entry)
        #expect(history.entries == [entry])
        history.lock()
        #expect(history.state == .locked)
        #expect(history.entries == [])
        #expect(history.last == entry) // stays in memory
        #expect(try unlocked().entries == [entry])
    }

    @Test func savingNeedsNoPasswordAfterARestart() throws {
        try ready().add(DictationEntry("one"))
        let restarted = open()
        #expect(restarted.last == nil)
        try restarted.add(DictationEntry("two"))
        #expect(restarted.last?.text == "two")
        #expect(try texts(unlocked()) == ["two", "one"])
        #expect(try unlocked().last?.text == "two")
    }

    @Test func wrongPassword() throws {
        _ = try ready()
        let key = try #require(open().lockedKey)
        #expect(throws: HistoryKey.Failure.wrongPassword) { try key.unlock(with: "Geheim") }
        #expect(throws: HistoryKey.Failure.wrongPassword) { try key.unlock(with: "") }
        #expect(throws: HistoryKey.Failure.wrongPassword) { try key.changingPassword(from: "x", to: "y") }
    }

    @Test func theSamePasswordTypedDifferently() throws {
        let key = try HistoryKey.make(password: "T\u{FC}r", rounds: 10).key
        _ = try key.unlock(with: "Tu\u{308}r")
    }

    @Test func changingThePasswordKeepsTheEntries() throws {
        let history = try ready()
        try history.add(DictationEntry("old"))
        let before = try Data(contentsOf: file)
        let (key, privateKey) = try #require(history.lockedKey).changingPassword(from: "geheim", to: "neu")
        try history.use(key, privateKey)
        #expect(try Data(contentsOf: file) == before)
        let restarted = open()
        let new = try #require(restarted.lockedKey)
        #expect(throws: HistoryKey.Failure.wrongPassword) { try new.unlock(with: "geheim") }
        restarted.unlock(try new.unlock(with: "neu"))
        #expect(texts(restarted) == ["old"])
    }

    @Test func aChangedEntryIsRejectedAlone() throws {
        let history = try ready()
        for text in ["one", "two", "three"] { try history.add(DictationEntry(text)) }
        var lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)

        var changed = try JSONDecoder().decode(HistoryKey.Sealed.self, from: Data(lines[1].utf8))
        changed.data[changed.data.startIndex + 3] ^= 1
        lines[1] = String(decoding: try JSONEncoder().encode(changed), as: UTF8.self)
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        #expect(try texts(unlocked()) == ["three", "one"])
    }

    @Test func swappedIDsAreRejected() throws {
        let history = try ready()
        for text in ["one", "two", "three"] { try history.add(DictationEntry(text)) }
        var sealed = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(HistoryKey.Sealed.self, from: Data($0.utf8)) }
        (sealed[0].id, sealed[1].id) = (sealed[1].id, sealed[0].id)
        try sealed.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }.joined(separator: "\n")
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(try texts(unlocked()) == ["three"])
    }

    @Test func nothingReadableIsOnDisk() throws {
        let history = try ready()
        try history.add(DictationEntry("Donaudampfschiff"))
        for url in [file, keyFile] {
            let data = try Data(contentsOf: url)
            for secret in ["Donaudampfschiff", "geheim", "seconds", "date"] {
                #expect(data.range(of: Data(secret.utf8)) == nil)
                #expect(data.range(of: Data(Data(secret.utf8).base64EncodedString().dropLast(4).utf8)) == nil)
            }
            #expect(try mode(url) == 0o600)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["dictations.jsonl", "history-key.json"])
    }

    @Test func nothingIsWrittenWithoutAPassword() throws {
        let history = open(limit: 2)
        for text in ["one", "two", "three"] { try history.add(DictationEntry(text)) }
        #expect(texts(history) == ["three", "two"])
        #expect(history.last?.text == "three")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        // Setting one later saves what is there.
        let (key, privateKey) = try HistoryKey.make(password: "geheim", rounds: 10)
        try history.use(key, privateKey)
        #expect(try texts(unlocked()) == ["three", "two"])
    }

    @Test func limit() throws {
        let history = try ready(limit: 3)
        for i in 1...5 { try history.add(DictationEntry("\(i)")) }
        #expect(texts(history) == ["5", "4", "3"])
        history.limit = 2
        #expect(texts(history) == ["5", "4"])
        history.limit = 0
        #expect(history.last == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try history.add(DictationEntry("6"))
        #expect(history.last == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func zeroAtTheStartDeletesToo() throws {
        try ready().add(DictationEntry("one"))
        _ = open(limit: 0)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func brokenLinesAreSkipped() throws {
        let history = try ready()
        try history.add(DictationEntry("one"))
        try (String(contentsOf: file, encoding: .utf8) + "{\"id\": broken\n\n[]\n").write(to: file, atomically: true, encoding: .utf8)
        try history.add(DictationEntry("two"))
        #expect(texts(history) == ["two", "one"])
    }

    @Test func removeSearchClear() throws {
        let history = try ready()
        for text in ["Äpfel kaufen", "Birnen kaufen", "Schlafen"] { try history.add(DictationEntry(text)) }
        #expect(history.search("kaufen APFEL").map(\.text) == ["Äpfel kaufen"])
        #expect(history.search("").count == 3)
        try history.remove(try #require(history.entries.first).id)
        #expect(texts(history) == ["Birnen kaufen", "Äpfel kaufen"])
        #expect(history.last?.text == "Birnen kaufen")
        try history.clear()
        #expect(history.state == .noPassword)
        #expect(history.last == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [])
    }

    @Test func aDamagedKeyIsNotReplaced() throws {
        try ready().add(DictationEntry("one"))
        try Data("{}".utf8).write(to: keyFile)
        let history = open()
        #expect(history.state == .damaged)
        try history.add(DictationEntry("two")) // in memory
        #expect(history.last?.text == "two")
        let (key, privateKey) = try HistoryKey.make(password: "neu", rounds: 10)
        #expect(throws: HistoryKey.Failure.unsupported) { try history.use(key, privateKey) }
        try history.clear()
        try history.use(key, privateKey)
    }
}
