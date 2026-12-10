import CryptoKit
import Foundation

public struct DictationEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    /// How long the dictation took.
    public var seconds: Double
    public var text: String

    public init(_ text: String, seconds: Double = 0, date: Date = Date(), id: UUID = UUID()) {
        self.id = id; self.date = date; self.seconds = seconds; self.text = text
    }
}

/// The latest dictations, encrypted on disk. Adding needs no password, reading does. Until a password is
/// set, they are only in memory.
public final class DictationHistory {
    public enum State { case noPassword, locked, unlocked, damaged }

    private let file: URL, keyFile: URL
    private var key: HistoryKey?
    private var privateKey: Curve25519.KeyAgreement.PrivateKey?
    /// Newest first, while there is no password.
    private var unsaved: [DictationEntry] = []
    /// The latest one since Beacon started. It can be had again without the password.
    private var latest: DictationEntry?

    /// How many are kept. 0 keeps none and deletes those there are.
    public var limit: Int { didSet { if limit != oldValue { trim() } } }

    public init(folder: URL = ConfigLocation.supportDirectory, limit: Int) {
        file = folder.appendingPathComponent("dictations.jsonl")
        keyFile = folder.appendingPathComponent("history-key.json")
        self.limit = limit
        key = (try? Data(contentsOf: keyFile)).flatMap { try? JSONDecoder().decode(HistoryKey.self, from: $0) }
        trim()
    }

    public var state: State {
        if privateKey != nil { return .unlocked }
        if key != nil { return .locked }
        return FileManager.default.fileExists(atPath: keyFile.path) ? .damaged : .noPassword
    }

    /// What "paste last" inserts. After a start there is nothing until the history is unlocked.
    public var last: DictationEntry? { latest ?? entries.first }

    /// Newest first; empty while it is locked. Entries that can't be read are left out.
    public var entries: [DictationEntry] {
        guard key != nil else { return unsaved }
        guard let privateKey else { return [] }
        return lines.reversed().compactMap { try? HistoryKey.open($0, with: privateKey) }
    }

    /// Those that contain every word of `query`.
    public func search(_ query: String) -> [DictationEntry] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return entries.filter { entry in
            words.allSatisfy { entry.text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    public func add(_ entry: DictationEntry) throws {
        guard limit > 0 else { return }
        latest = entry
        if let key {
            try write((lines + [try key.seal(entry)]).suffix(limit))
        } else {
            unsaved = Array(([entry] + unsaved).prefix(limit))
        }
    }

    public func remove(_ id: UUID) throws {
        if latest?.id == id { latest = nil }
        unsaved.removeAll { $0.id == id }
        let all = lines, rest = all.filter { $0.id != id }
        if rest.count < all.count { try write(rest[...]) }
    }

    /// Deletes everything, the keys included: the way out when the password is forgotten.
    public func clear() throws {
        (key, privateKey, latest, unsaved) = (nil, nil, nil, [])
        for url in [file, keyFile] where FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    // MARK: Password

    /// The key to unlock or to change the password of. Both are slow and don't belong on the main thread,
    /// so they are done with the key itself, and the result comes back through `use`.
    public var lockedKey: HistoryKey? { key }

    /// Starts to use a new key, or the old one with a new password. What was only in memory is saved.
    public func use(_ new: HistoryKey, _ privateKey: Curve25519.KeyAgreement.PrivateKey) throws {
        guard state != .damaged else { throw HistoryKey.Failure.unsupported }
        try Self.write(try JSONEncoder().encode(new), to: keyFile)
        let isFirst = key == nil
        (key, self.privateKey) = (new, privateKey)
        // Lines from a key that is gone can't be read by anyone.
        if isFirst { try write(try unsaved.reversed().map(new.seal)[...]) }
        unsaved = []
    }

    public func unlock(_ privateKey: Curve25519.KeyAgreement.PrivateKey) { if key != nil { self.privateKey = privateKey } }

    public func lock() { privateKey = nil }

    // MARK: File

    /// One entry per line, the newest at the end. Broken lines are skipped.
    private var lines: [HistoryKey.Sealed] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(HistoryKey.Sealed.self, from: $0) }
    }

    private func trim() {
        unsaved = Array(unsaved.prefix(limit))
        if limit == 0 {
            latest = nil
            try? FileManager.default.removeItem(at: file)
        } else {
            let lines = lines
            if lines.count > limit { try? write(lines.suffix(limit)) }
        }
    }

    private func write(_ lines: ArraySlice<HistoryKey.Sealed>) throws {
        let encoder = JSONEncoder()
        var data = Data()
        for line in lines { data += try encoder.encode(line) + [UInt8(ascii: "\n")] }
        try Self.write(data, to: file)
    }

    /// Replaces the file in one go; nobody else can read it at any time.
    private static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let new = url.appendingPathExtension("new")
        guard fm.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(new.path, url.path) == 0 else {
            try? fm.removeItem(at: new)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
