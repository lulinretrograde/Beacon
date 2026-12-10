import Foundation

/// Scores how well a typed query matches a name. Higher is better; nil means no match.
///
/// Scores fall into tiers 1000 apart: exact, prefix, word starts, substring, subsequence,
/// words in any order.
/// Inside a tier a penalty of at most 99 orders the matches, which leaves room for a ranking
/// boost below 900 without ever lifting a match into a better tier.
public enum FuzzyMatcher {
    public static let exact = 6000
    public static let prefix = 5000
    public static let wordStarts = 4000
    public static let substring = 3000
    public static let subsequence = 2000
    public static let anyOrder = 1000

    public static func score(_ query: String, _ name: String) -> Int? {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return 0 }
        let n = name.lowercased()
        let lengthPenalty = min(99, max(0, n.count - q.count))

        if n == q { return exact }
        if n.hasPrefix(q) { return prefix - lengthPenalty }
        if matchesWordStarts(q, words(of: name)) { return wordStarts - lengthPenalty }
        if let r = n.range(of: q) {
            let offset = n.distance(from: n.startIndex, to: r.lowerBound)
            return substring - min(99, offset * 4 + lengthPenalty / 4)
        }
        if let gaps = subsequenceGaps(Array(q.filter { $0 != " " }), Array(n)) {
            return subsequence - min(99, gaps * 3 + lengthPenalty / 4)
        }
        if matchesAnyOrder(q, words(of: name)) { return anyOrder - lengthPenalty }
        return nil
    }

    /// Ranks items by score, best first; ties keep their original order.
    /// `boost` adds a bonus per item (e.g. from usage), meant to stay below 900.
    public static func rank<T>(_ query: String, _ items: [T], name: (T) -> String,
                               boost: (T) -> Int = { _ in 0 }) -> [T] {
        rank(items, score: { score(query, name($0)) }, boost: boost)
    }

    /// The same for items that work out their own score.
    public static func rank<T>(_ items: [T], score: (T) -> Int?, boost: (T) -> Int = { _ in 0 }) -> [T] {
        var hits: [(item: T, score: Int, index: Int)] = []
        for (i, item) in items.enumerated() {
            if let s = score(item) { hits.append((item, s + boost(item), i)) }
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return hits.map(\.item)
    }

    static let separators: Set<Character> = [" ", "-", "_", ".", ":", "/", "(", ")"]

    /// Splits a name into lowercase words at separators and at lower→upper case changes ("PhotoBooth").
    static func words(of name: String) -> [String] {
        var out: [String] = []
        var current = ""
        var previousWasLower = false
        for ch in name {
            if separators.contains(ch) {
                if !current.isEmpty { out.append(current) }
                current = ""
                previousWasLower = false
                continue
            }
            if ch.isUppercase && previousWasLower && !current.isEmpty {
                out.append(current)
                current = ""
            }
            current.append(contentsOf: ch.lowercased())
            previousWasLower = ch.isLowercase
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// True when the query can be spelled out of word beginnings, in order:
    /// "sys set" and "sysset" → System Settings, "vsc" → Visual Studio Code.
    static func matchesWordStarts(_ query: String, _ words: [String]) -> Bool {
        let q = Array(query.filter { $0 != " " })
        let ws = words.map(Array.init)
        guard !q.isEmpty, ws.count > 1 else { return false }

        func match(_ qi: Int, _ wi: Int) -> Bool {
            if qi == q.count { return true }
            guard wi < ws.count else { return false }
            let word = ws[wi]
            var common = 0
            while common < word.count, qi + common < q.count, word[common] == q[qi + common] { common += 1 }
            // Take as much of this word as possible first, then less; or skip the word.
            var take = common
            while take > 0 {
                if match(qi + take, wi + 1) { return true }
                take -= 1
            }
            return match(qi, wi + 1)
        }
        // The first query letter must begin a word, so "ttings" doesn't count.
        return match(0, 0)
    }

    /// True when each of at least two query words begins a different word of the name:
    /// "code visual" → Visual Studio Code.
    static func matchesAnyOrder(_ query: String, _ words: [String]) -> Bool {
        let typed = query.split(whereSeparator: separators.contains)
        guard typed.count > 1, typed.count <= words.count else { return false }
        var free = words
        // Longest first: a shorter one that begins the same way fits wherever the longer one does, not the reverse.
        for word in typed.sorted(by: { $0.count > $1.count }) {
            guard let i = free.firstIndex(where: { $0.hasPrefix(word) }) else { return false }
            free.remove(at: i)
        }
        return true
    }

    /// Total characters skipped while finding every query character in order; nil if impossible.
    static func subsequenceGaps(_ q: [Character], _ n: [Character]) -> Int? {
        guard !q.isEmpty else { return 0 }
        var qi = 0, gaps = 0, lastHit = -1
        for (ni, ch) in n.enumerated() where qi < q.count && ch == q[qi] {
            if lastHit >= 0 { gaps += ni - lastHit - 1 }
            lastHit = ni
            qi += 1
        }
        return qi == q.count ? gaps : nil
    }
}
