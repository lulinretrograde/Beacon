import Foundation
import NaturalLanguage

/// Writes spoken numbers as digits, in English and German: "two hundred and fifty" is "250",
/// "dreiundzwanzig" is "23". Words that only look like numbers stay: "no one", "two thirds".
public struct NumberWords: Sendable {
    /// A word and the punctuation after it.
    struct Token {
        var core: String
        var mark: String
    }

    enum Match: Equatable {
        case none
        /// The words so far may be the beginning of a longer number.
        case partial
        case number(count: Int, text: String)
    }

    /// The language of the text around, when it is clear.
    private let language: NLLanguage?

    /// `text` is everything known so far; its language decides about words like "elf".
    public init(context text: String) {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        language = recognizer.languageHypotheses(withMaximum: 1).first { $0.value >= 0.8 }?.key
        isOff = language != nil && language != .english && language != .german && text.split(separator: " ").count >= 4
    }

    /// Other languages are left alone.
    private let isOff: Bool

    public static func digits(in text: String) -> String {
        let reader = NumberWords(context: text)
        var ranges: [Range<String.Index>] = [], tokens: [Token] = []
        var at = text.startIndex
        while let start = text[at...].firstIndex(where: { !$0.isWhitespace }) {
            let end = text[start...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            let (core, mark) = LiveTranscript.split(String(text[start..<end]))
            tokens.append(Token(core: core, mark: mark))
            ranges.append(start..<end)
            at = end
        }
        var out = "", copied = text.startIndex, i = 0
        while i < tokens.count {
            guard case .number(let count, let digits) = reader.match(tokens[i...], before: tokens[..<i].map(\.core), final: true) else {
                i += 1
                continue
            }
            out += text[copied..<ranges[i].lowerBound] + digits + tokens[i + count - 1].mark
            copied = ranges[i + count - 1].upperBound
            i += count
        }
        return out + text[copied...]
    }

    /// The same for "drei", "three" and "3": the model changes its mind about how it writes a number.
    static func key(_ word: String) -> String {
        switch atom(word) {
        case .unit(let n)?, .below100(let n)?, .tens(let n)?, .whole(let n)?: return String(n)
        default: return word.lowercased()
        }
    }

    static func isNumber(_ word: String) -> Bool {
        if word.contains(where: \.isNumber) { return true }
        switch atom(word) {
        case nil, .and?: return false
        default: return true
        }
    }

    // MARK: Matching

    /// The number that `tokens` begin with. `before` are the words in front of them; `final` means
    /// that nothing follows the last token.
    func match(_ tokens: ArraySlice<Token>, before: [String], final: Bool) -> Match {
        guard !isOff, let first = tokens.first else { return .none }
        let tokens = Array(tokens)
        if let hyphenated = hyphenated(first) { return hyphenated }
        if first.core.lowercased() == "one", before.last?.lowercased() != "no", Self.atoms(first.core) == [.unit(1)] {
            // "one, two, three"
            if tokens.count == 1, !final { return .partial }
            if tokens.count > 1, !first.mark.isEmpty, value(tokens[1].core) == 2 { return .number(count: 1, text: "1") }
        }
        guard let read = read(tokens) else { return .none }
        // Punctuation ends a number, so only a number at the very end may go on.
        if !final, read.count == tokens.count, tokens[read.count - 1].mark.isEmpty { return .partial }
        if !final, read.needsMore { return .partial }

        let next = tokens[read.count - 1].mark.isEmpty && tokens.count > read.count ? tokens[read.count].core.lowercased() : nil
        if let next, Self.fractions.contains(next) { return .none }
        if read.count == 1, staysAWord(first.core, before: before.suffix(2).map { $0.lowercased() }, next: next) { return .none }
        if read.isGermanOrdinal, next == nil { return .none } // "am 23." would look like the end of a sentence
        guard read.text != tokens[..<read.count].map(\.core).joined(separator: " ") else { return .none }
        return .number(count: read.count, text: read.text)
    }

    /// Single words that are more often not meant as a number.
    private func staysAWord(_ word: String, before: [String], next: String?) -> Bool {
        let lower = word.lowercased(), last = before.last
        switch lower {
        case "one":
            // "page one", "one percent", "one, two, three"; otherwise it is "no one", "one day", "the one".
            if let last, Self.numbered.contains(last) || value(last) != nil { return false }
            if let next, Self.measures.contains(next) || value(next) != nil { return false }
            return true
        case "acht":
            return word == "Acht" && last != nil // "in Acht nehmen"
        case "null":
            return language != .german || ["ahnung", "bock", "und"].contains(next)
        case "elf":
            return language == .english
        case "tausend":
            return next == "dank"
        default:
            // "one or two", "ein bis zwei": half digits, half words would look odd.
            if before.count == 2, ["or", "to", "oder", "bis"].contains(before[1]),
               ["one", "ein", "eine", "einen", "einer", "a"].contains(before[0]) { return true }
            return last == "the" && next == "of" // "the two of us"
        }
    }

    private func value(_ word: String) -> Int? {
        if let n = Int(word) { return n }
        switch Self.atom(word) {
        case .unit(let n)?, .below100(let n)?, .tens(let n)?, .whole(let n)?: return n
        default: return nil
        }
    }

    /// "twenty-five" goes the normal way; this is for "five-year-old" and "twenty-five-year-old".
    private func hyphenated(_ token: Token) -> Match? {
        let parts = token.core.split(separator: "-").map(String.init)
        guard parts.count > 1, Self.atoms(token.core) == nil else { return nil }
        let count = parts.prefix { Self.atom($0) != nil }.count
        guard count > 0, parts[0].lowercased() != "one", !Self.fractions.contains(parts[count].lowercased()),
              let read = read([Token(core: parts[..<count].joined(separator: "-"), mark: "")]), read.count == 1 else { return Match.none }
        return .number(count: 1, text: ([read.text] + parts[count...]).joined(separator: "-"))
    }

    // MARK: Reading

    private struct Read {
        var text: String
        var count: Int
        var isGermanOrdinal = false
        /// A word like "point" was the last one: what follows decides.
        var needsMore = false
    }

    private func read(_ tokens: [Token]) -> Read? {
        /// The atoms of the token at `i`, if it continues what came before without punctuation.
        func atoms(_ i: Int) -> [Atom]? {
            guard i < tokens.count, i == 0 || tokens[i - 1].mark.isEmpty else { return nil }
            return Self.atoms(tokens[i].core)
        }
        func word(_ i: Int) -> String? {
            i < tokens.count && (i == 0 || tokens[i - 1].mark.isEmpty) ? tokens[i].core.lowercased() : nil
        }

        var number = Accumulator()
        var i = 0
        var isGerman = false
        var needsMore = false
        while let next = atoms(i) {
            if next == [.and] {
                guard number.takesAnd else { break }
                if i + 1 == tokens.count, tokens[i].mark.isEmpty { needsMore = true; break }
                guard let after = atoms(i + 1), after.first?.isBelow100 == true else { break }
                i += 1
                continue
            }
            if case .ordinal(let n, let suffix)? = next.last {
                // "twenty second" is a date only next to one; otherwise it is a length of time.
                if n == 2, next.count == 1, word(i + 1) != "of" { if i + 1 == tokens.count { needsMore = true }; break }
                var whole = number
                guard next.dropLast().allSatisfy({ whole.add($0) }), whole.add(.unitOrTeen(n)), whole.value >= 13 else { break }
                return Read(text: "\(whole.value)\(suffix)", count: i + 1)
            }
            if case .germanOrdinal(let n)? = next.first {
                guard i == 0 else { break }
                return Read(text: "\(n).", count: 1, isGermanOrdinal: true)
            }
            var longer = number
            guard next.allSatisfy({ longer.add($0) }) else { break }
            number = longer
            if next.contains(where: \.isGerman) || Self.germanWords.contains(tokens[i].core.lowercased()) { isGerman = true }
            i += 1
        }
        guard i > 0, !number.isEmpty else { return nil }

        // "nineteen eighty four", "twenty twenty six"
        if (18...20).contains(number.value), !isGerman, let second = atoms(i), second.first?.isBelow100 == true {
            var rest = Accumulator(), j = i
            while let next = atoms(j), next.allSatisfy(\.isBelow100) {
                var longer = rest
                guard next.allSatisfy({ longer.add($0) }) else { break }
                rest = longer
                j += 1
            }
            if (10...99).contains(rest.value) { return Read(text: "\(number.value)\(rest.value)", count: j) }
        }

        // "three point one four", "drei Komma fünf"
        if let point = word(i), point == "point" || point == "komma" {
            if i + 1 == tokens.count, tokens[i].mark.isEmpty {
                return Read(text: format(number.value, isGerman), count: i, needsMore: true)
            }
            var decimals = "", j = i + 1
            while let next = word(j), let digit = value(next) ?? (next == "null" ? 0 : nil),
                  digit < 10 || decimals.isEmpty { decimals += String(digit); j += 1 }
            if !decimals.isEmpty {
                return Read(text: "\(number.value)\(point == "komma" ? "," : ".")\(decimals)", count: j)
            }
        }
        return Read(text: format(number.value, isGerman), count: i, needsMore: needsMore)
    }

    /// From 10,000 on with separators; below that they would spoil years.
    private func format(_ n: Int, _ isGerman: Bool) -> String {
        guard n >= 10_000 else { return String(n) }
        let separator = isGerman || language == .german ? "." : ","
        var digits = String(n), out = ""
        while digits.count > 3 { out = separator + digits.suffix(3) + out; digits.removeLast(3) }
        return digits + out
    }

    /// Puts number words together: 2, hundred, 50 is 250.
    private struct Accumulator {
        private var total = 0
        private var current: Int?
        private var last: Atom?

        var value: Int { total + (current ?? 0) }
        var isEmpty: Bool { last == nil }
        var takesAnd: Bool {
            switch last {
            case .hundred, .thousand: return true
            default: return false
            }
        }

        /// False when the word can't continue this number.
        mutating func add(_ atom: Atom) -> Bool {
            let opensGroup = isEmpty || takesAnd
            switch atom {
            case .unit(let n), .unitOrTeen(let n):
                var fits = opensGroup
                if case .tens? = last, n < 10, n > 0 { fits = true }
                guard fits, n > 0 || isEmpty else { return false }
                current = (current ?? 0) + n
            case .below100(let n), .tens(let n):
                guard opensGroup else { return false }
                current = (current ?? 0) + n
            case .whole(let n):
                guard isEmpty || (n < 1000 && last == .thousand(german: true)) else { return false }
                current = (current ?? 0) + n
            case .hundred(let german):
                guard let c = current ?? (german && !isHundred ? 1 : nil), (1...99).contains(c), !isHundred else { return false }
                current = c * 100
            case .thousand(let german):
                guard total == 0, let c = current ?? (german ? 1 : nil), (1...999).contains(c) else { return false }
                total = c * 1000
                current = nil
            default:
                return false
            }
            last = atom
            return true
        }

        private var isHundred: Bool { if case .hundred? = last { return true }; return false }
    }

    // MARK: Words

    private enum Atom: Equatable {
        case unit(Int), unitOrTeen(Int), below100(Int), tens(Int)
        /// A number in one word or in digits: "zweihundertfünfzig", "250".
        case whole(Int)
        case hundred(german: Bool), thousand(german: Bool)
        case and
        case ordinal(Int, String), germanOrdinal(Int)

        var isBelow100: Bool {
            switch self {
            case .unit, .below100, .tens: return true
            default: return false
            }
        }

        var isGerman: Bool {
            switch self {
            case .hundred(true), .thousand(true): return true
            default: return false
            }
        }
    }

    /// nil unless the whole word is made of number words.
    private static func atoms(_ word: String) -> [Atom]? {
        if let one = atom(word) { return [one] }
        let parts = word.split(separator: "-").map { atom(String($0)) }
        return parts.count > 1 && !parts.contains(nil) ? parts.compactMap { $0 } : nil
    }

    private static func atom(_ word: String) -> Atom? {
        let w = word.lowercased()
        if let a = english[w] { return a }
        if !w.isEmpty, w.count <= 6, w.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(w), w == String(n) { return .whole(n) }
        if w == "hundert" { return .hundred(german: true) }
        if w == "tausend" { return .thousand(german: true) }
        if w == "null" { return .unit(0) }
        if w == "ein" { return nil }
        if let n = german(w) { return n < 10 ? .unit(n) : n < 100 ? .below100(n) : .whole(n) }
        for ending in ["sten", "ster", "stes", "stem", "ste", "ten", "ter", "tes", "tem", "te"] where w.hasSuffix(ending) {
            // 13th to 19th end in "te", from the 20th on it is "ste".
            if let n = german(String(w.dropLast(ending.count))), n >= 13, ending.hasPrefix("s") == !(13...19).contains(n % 100) {
                return .germanOrdinal(n)
            }
        }
        return nil
    }

    private static let english: [String: Atom] = {
        var words: [String: Atom] = ["hundred": .hundred(german: false), "thousand": .thousand(german: false), "and": .and, "zero": .unit(0)]
        for (i, w) in ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"].enumerated() { words[w] = .unit(i + 1) }
        for (i, w) in ["ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"].enumerated() {
            words[w] = .below100(i + 10)
        }
        for (i, w) in ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"].enumerated() {
            words[w] = .tens((i + 2) * 10)
            words[w.dropLast() + "ieth"] = .ordinal((i + 2) * 10, "th")
        }
        for (i, w) in ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth",
                       "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth"].enumerated() {
            words[w] = .ordinal(i + 1, i < 3 ? ["st", "nd", "rd"][i] : "th")
        }
        return words
    }()

    private static let germanSmall: [String: Int] = [
        "ein": 1, "eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9,
        "zehn": 10, "elf": 11, "zwölf": 12, "dreizehn": 13, "vierzehn": 14, "fünfzehn": 15, "sechzehn": 16, "siebzehn": 17,
        "achtzehn": 18, "neunzehn": 19, "zwanzig": 20, "dreißig": 30, "dreissig": 30, "vierzig": 40, "fünfzig": 50, "sechzig": 60,
        "siebzig": 70, "achtzig": 80, "neunzig": 90,
    ]
    private static let germanWords = Set(germanSmall.keys).union(["hundert", "tausend"])

    /// "neunzehnhundertvierundachtzig" is 1984.
    private static func german(_ word: String) -> Int? {
        func below100(_ s: String) -> Int? {
            if let n = germanSmall[s] { return n }
            guard let und = s.range(of: "und"), let unit = germanSmall[String(s[..<und.lowerBound])], unit < 10,
                  let tens = germanSmall[String(s[und.upperBound...])], tens >= 20 else { return nil }
            return tens + unit
        }
        func split(_ s: String, at name: String, _ factor: Int, _ part: (String) -> Int?) -> Int? {
            guard let r = s.range(of: name) else { return part(s) }
            let left = String(s[..<r.lowerBound])
            var right = String(s[r.upperBound...])
            if right.hasPrefix("und"), right.count > 3 { right.removeFirst(3) }
            guard let l = left.isEmpty ? 1 : part(left), let r = right.isEmpty ? 0 : part(right), r < factor else { return nil }
            return l * factor + r
        }
        return split(word, at: "tausend", 1000) { split($0, at: "hundert", 100, below100) }
    }

    /// After these a number stays in words: "two thirds", "drei Viertel".
    private static let fractions: Set<String> = [
        "half", "halves", "third", "thirds", "quarter", "quarters", "fourths", "fifths", "sixths", "eighths", "tenths",
        "drittel", "viertel", "fünftel", "sechstel", "achtel", "zehntel",
    ]
    /// "page one" counts, as does "one percent".
    private static let numbered: Set<String> = [
        "page", "version", "number", "chapter", "step", "option", "level", "phase", "part", "room", "line", "day", "week", "section",
        "figure", "table", "item", "point", "task", "issue", "channel", "track", "episode", "season", "plus", "minus", "times", "equals",
    ]
    private static let measures: Set<String> = [
        "hundred", "thousand", "million", "billion", "percent", "point", "euro", "euros", "dollar", "dollars", "pound", "cent", "cents",
        "o'clock", "am", "pm", "a.m", "p.m", "degree", "kilometer", "kilometers", "kilo", "meter", "meters", "mile", "gigabyte", "megabyte",
        "plus", "minus", "times",
    ]
}
