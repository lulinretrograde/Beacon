import Foundation
import NaturalLanguage

/// Words like "um" that are taken out of dictated text.
public struct FillerWords: Equatable, Sendable {
    public var words: [String]

    public static let standard = FillerWords(["um", "umm", "uhm", "uh", "uhh", "erm", "hm", "hmm", "äh", "ähm", "öhm"])

    /// Fillers that are ordinary words elsewhere: German "um fünf Uhr", Portuguese "um livro".
    private static let realWords: [String: Set<NLLanguage>] = ["um": [.german, .portuguese]]

    public init(_ words: [String]) {
        var seen = Set<String>()
        self.words = words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    // MARK: File

    /// One word or phrase per line; "#" starts a comment.
    public init(fileText: String) {
        self.init(fileText.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasPrefix("#") })
    }

    public var fileText: String {
        (["# Beacon takes these out of dictated text. One word or phrase per line."] + words).joined(separator: "\n") + "\n"
    }

    /// The saved list, or the standard one when none was saved.
    public static func load(from url: URL = ConfigLocation.fillerWordsFile) -> FillerWords {
        (try? String(contentsOf: url, encoding: .utf8)).map(FillerWords.init(fileText:)) ?? .standard
    }

    public func save(to url: URL = ConfigLocation.fillerWordsFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileText.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: Removing

    /// `text` without the fillers, with commas and capitals put right around the gaps.
    public func remove(from text: String) -> String {
        let language = Self.language(of: text)
        let active = words.filter { word in
            guard let language, let real = Self.realWords[word.lowercased()] else { return true }
            return !real.contains(language)
        }
        guard !active.isEmpty else { return text }

        // Longest first, so that a phrase wins over a word it starts with.
        let any = active.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        // Whole words only: "uh-huh" and "umbrella" stay.
        let filler = "(?<![\\p{L}\\p{N}])(?<![\\p{L}\\p{N}]['’-])(?:\(any))(?!['’-]?[\\p{L}\\p{N}])"
        // A run of fillers, with the punctuation before and after it.
        let pattern = "(,?)\\s*\(filler)(?:[\\s,.…]+\(filler))*\\s*([,.…!?;:]*)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }

        var out = ""
        var rest = text.startIndex
        var capitalize = false
        func append(_ piece: Substring) {
            guard !piece.isEmpty else { return }
            if !out.isEmpty, out.last?.isWhitespace == false, piece.first?.isWhitespace == false,
               piece.first.map({ $0.isLetter || $0.isNumber }) == true { out.append(" ") }
            var piece = piece
            if out.isEmpty || out.last?.isWhitespace == true { piece = piece.drop(while: \.isWhitespace) }
            if capitalize, let i = piece.firstIndex(where: { !$0.isWhitespace }) {
                out += piece[..<i] + piece[i].uppercased() + piece[piece.index(after: i)...]
                capitalize = false
            } else {
                out += piece
            }
        }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let before = Range(match.range(at: 1), in: text),
                  let after = Range(match.range(at: 2), in: text) else { continue }
            append(text[rest..<range.lowerBound])
            rest = range.upperBound
            let last = out.last { !$0.isWhitespace }
            if last == nil || ".!?…".contains(last!) {
                // The filler opened the sentence; what follows opens it now.
                capitalize = true
            } else if let mark = text[after].first(where: { $0 != "," }) {
                while out.last?.isWhitespace == true { out.removeLast() }
                out.append(mark)
            } else if !before.isEmpty {
                out.append(",")
            }
        }
        append(text[rest...])
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The fillers are left out: a few "um"s alone make English look Portuguese.
    private static func language(of text: String) -> NLLanguage? {
        let rest = text.split { !$0.isLetter }.filter { realWords[$0.lowercased()] == nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(rest.joined(separator: " "))
        return recognizer.dominantLanguage
    }
}
