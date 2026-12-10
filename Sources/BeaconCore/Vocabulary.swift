import Foundation

/// Names and terms to spell a certain way. Case, spaces and hyphens don't matter for finding them:
/// "swift ui", "Swift-UI" and "swiftui" all become "SwiftUI".
public struct Vocabulary: Equatable, Sendable {
    public let words: [String]
    /// The longest first, so that "SwiftUI" wins over "Swift".
    private let entries: [Entry]

    private struct Entry: Equatable {
        var text: String
        var key: String
        /// "iPhone" stays "iPhone", even where a sentence starts.
        var hasCapitals: Bool
    }

    enum Match: Equatable {
        case none
        /// The words so far may be the beginning of an entry.
        case partial
        /// `isFixed` means that the spelling must not be capitalized.
        case entry(count: Int, text: String, isFixed: Bool)
    }

    public init(_ words: [String]) {
        var seen = Set<String>()
        let entries = words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .map { Entry(text: $0, key: Self.key(LiveTranscript.split($0).core), hasCapitals: $0.contains(where: \.isUppercase)) }
            .filter { !$0.key.isEmpty && seen.insert($0.key).inserted }
        self.words = entries.map(\.text)
        self.entries = entries.sorted { $0.key.count > $1.key.count }
    }

    /// `text` with every entry spelled as in the list.
    public func apply(to text: String) -> String {
        guard !entries.isEmpty else { return text }
        return SpokenText(text).rewritten { tokens, before in
            guard case .entry(let count, let text, _) = match(tokens, startsSentence: before.last.map { LiveTranscript.endsSentence($0.mark) } ?? true,
                                                              final: true) else { return nil }
            return (count, text)
        }
    }

    func contains(_ word: String) -> Bool { entries.contains { $0.key == Self.key(word) } }

    /// The entry that `tokens` begin with. `final` means that nothing follows the last token.
    func match(_ tokens: ArraySlice<SpokenText.Token>, startsSentence: Bool = false, final: Bool) -> Match {
        guard let first = tokens.first else { return .none }
        for entry in entries {
            var rest = entry.key[...]
            for (i, token) in tokens.enumerated() {
                let key = Self.key(token.core)
                guard !key.isEmpty, rest.hasPrefix(key) else { break }
                rest = rest.dropFirst(key.count)
                if rest.isEmpty {
                    let capital = startsSentence && !entry.hasCapitals && first.core.first?.isUppercase == true
                    return .entry(count: i + 1, text: capital ? entry.text.prefix(1).uppercased() + entry.text.dropFirst() : entry.text,
                                  isFixed: entry.hasCapitals)
                }
                // A comma in between means that these are separate words.
                guard token.mark.isEmpty else { break }
                if i + 1 == tokens.count, !final { return .partial }
            }
        }
        return .none
    }

    /// How many words at the end of `a` and of `b` are the same entry, split up differently: the model may
    /// write "Swift UI" in one reading and "SwiftUI" in the next.
    func sameEntry(endOf a: ArraySlice<String>, and b: ArraySlice<String>) -> (a: Int, b: Int)? {
        for entry in entries {
            if let a = Self.count(atEndOf: a, joiningTo: entry.key), let b = Self.count(atEndOf: b, joiningTo: entry.key) { return (a, b) }
        }
        return nil
    }

    private static func count(atEndOf words: ArraySlice<String>, joiningTo key: String) -> Int? {
        var rest = key[...], count = 0
        for word in words.reversed() {
            let part = Self.key(word)
            guard !part.isEmpty, rest.hasSuffix(part) else { return nil }
            rest = rest.dropLast(part.count)
            count += 1
            if rest.isEmpty { return count }
        }
        return nil
    }

    private static func key(_ word: String) -> String {
        word.lowercased().filter { !$0.isWhitespace && !"-‐‑–".contains($0) }
    }
}

/// Text cut into words, each with the punctuation after it.
struct SpokenText {
    struct Token {
        var core: String
        var mark: String
    }

    private let text: String
    private var ranges: [Range<String.Index>] = []
    private var tokens: [Token] = []

    init(_ text: String) {
        self.text = text
        var at = text.startIndex
        while let start = text[at...].firstIndex(where: { !$0.isWhitespace }) {
            let end = text[start...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            let (core, mark) = LiveTranscript.split(String(text[start..<end]))
            tokens.append(Token(core: core, mark: mark))
            ranges.append(start..<end)
            at = end
        }
    }

    /// `rule` gets the words from each place on and those before it. It returns how many of them to
    /// replace by what, or nil to go on with the next word. The punctuation after them stays.
    func rewritten(_ rule: (ArraySlice<Token>, ArraySlice<Token>) -> (count: Int, text: String)?) -> String {
        var out = "", copied = text.startIndex, i = 0
        while i < tokens.count {
            guard let (count, new) = rule(tokens[i...], tokens[..<i]) else {
                i += 1
                continue
            }
            out += text[copied..<ranges[i].lowerBound] + new + tokens[i + count - 1].mark
            copied = ranges[i + count - 1].upperBound
            i += count
        }
        return out + text[copied...]
    }
}
