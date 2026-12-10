import Foundation

/// Remembers launches as a score that decays over time, so both frequent and recent use count.
/// Each launch adds 1; the score halves every `halfLife`.
public struct UsageRanker: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var score: Double
        public var updated: Date
    }

    public private(set) var entries: [String: Entry] = [:]
    public static let halfLife: TimeInterval = 3 * 24 * 60 * 60
    /// Scores below this are treated as unused (one launch about two weeks ago).
    public static let floor = 0.05

    public init() {}

    public func score(_ key: String, now: Date = Date()) -> Double {
        guard let e = entries[key] else { return 0 }
        let age = max(0, now.timeIntervalSince(e.updated))
        return e.score * pow(0.5, age / Self.halfLife)
    }

    public mutating func recordLaunch(_ key: String, now: Date = Date()) {
        entries[key] = Entry(score: score(key, now: now) + 1, updated: now)
    }

    /// A bonus for fuzzy ranking that approaches but never reaches 900.
    public func boost(_ key: String, now: Date = Date()) -> Int {
        let s = score(key, now: now)
        return Int(899 * s / (s + 2))
    }

    /// Items with real usage first, most used first; everything else keeps its order.
    public func ordered<T>(_ items: [T], now: Date = Date(), key: (T) -> String) -> [T] {
        let scored = items.enumerated().map { (item: $1, s: score(key($1), now: now), i: $0) }
        return scored.sorted { a, b in
            let ua = a.s >= Self.floor, ub = b.s >= Self.floor
            if ua != ub { return ua }
            if ua, a.s != b.s { return a.s > b.s }
            return a.i < b.i
        }.map(\.item)
    }

    /// Drops entries that have decayed to nothing.
    public mutating func prune(now: Date = Date()) {
        entries = entries.filter { score($0.key, now: now) >= Self.floor }
    }

    public static func load(from url: URL) -> UsageRanker {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let r = try? dec.decode(UsageRanker.self, from: data) else { return UsageRanker() }
        return r
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
