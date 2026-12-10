import Foundation

public struct LiveWord: Equatable, Sendable {
    /// With the punctuation that follows it: "Safari,".
    public var text: String
    /// Seconds since the recording started.
    public var start: Double
    public var end: Double

    public init(_ text: String, start: Double, end: Double) {
        self.text = text; self.start = start; self.end = end
    }
}

/// Turns repeated readings of a growing recording into text that only ever grows.
///
/// Each reading may still change its mind about the latest words, and text typed into another app can't
/// be taken back. So a word comes out once two readings in a row agree on it and more speech or a pause
/// follows it. Its punctuation waits for the next word, because that depends on how the sentence goes on.
public struct LiveTranscript: Sendable {
    /// All text so far.
    public private(set) var text = ""
    /// When the last finished word began and ended.
    public private(set) var lastWord: LiveWord?

    private static let marks = CharacterSet(charactersIn: ".,;:!?…")
    /// This much quiet after the last word means that it is complete.
    private static let pause = 0.5
    /// Words this close to the end of the recording may be made up: cut off in the middle of a
    /// sentence, the model likes to finish it, with all its guesses in the last few hundredths.
    private static let edge = 0.25
    /// Numbers wait longer, because they grow: 3 becomes 3.5, and 200 becomes 250.
    private static let numberEdge = 0.6
    /// "to" and "for" may still turn into "two hundred" and "four hundred".
    private static let soundsLikeNumber: Set<String> = ["to", "too", "for"]
    private static let soundsLikeNumberEdge = 0.6

    private var previous: [String] = []
    /// The last few finished words, fillers included, to find the place again in the next reading.
    private var recent: [String] = []
    /// The punctuation after the last finished word when it was last seen; a cut may hide the word.
    private var seenMark = ""
    private var isFirstInSentence = false
    /// What belongs between the text so far and the next word.
    private var mark = ""
    private var lastWasFiller = false
    private var capitalize = false

    public init() {}

    /// Takes the latest reading and returns the text to add. `audioEnd` is the length of the recording
    /// in seconds; `final` means that no more will follow.
    public mutating func update(_ words: [LiveWord], audioEnd: Double, fillers: FillerWords, vocabulary: Vocabulary = Vocabulary([]),
                                digits: Bool = false, final: Bool = false) -> String {
        let before = text.endIndex
        let offset = text.distance(from: text.startIndex, to: before)
        let next = firstNewIndex(in: words, vocabulary)
        let fresh = Array(words[next...])
        if next > 0, lastWord != nil {
            lastWord = words[next - 1] // its time gets more exact with what follows
            seenMark = Self.split(words[next - 1].text).mark
        }
        let cores = fresh.map { Self.split($0.text).core }
        let keys = cores.map(NumberWords.key)

        var ready = fresh.count
        if !final {
            ready = zip(keys, previous).prefix { $0 == $1 }.count
            ready = min(ready, zip(fresh, cores).prefix {
                let edge = NumberWords.isNumber($1) ? Self.numberEdge
                    : digits && Self.soundsLikeNumber.contains($1.lowercased()) ? Self.soundsLikeNumberEdge : Self.edge
                return audioEnd - $0.end >= edge
            }.count)
            if ready == fresh.count, let last = fresh.last, audioEnd - last.end < Self.pause { ready -= 1 }
            ready = max(0, ready)
        }

        let all = words.map(\.text).joined(separator: " ")
        let phrases = fillers.phrases(in: all)
        let numbers = digits ? NumberWords(context: all) : nil
        let tokens = fresh.map { word in
            let (core, mark) = Self.split(word.text)
            return NumberWords.Token(core: core, mark: mark)
        }
        // After a longer pause a number is complete, even if it could go on.
        let isOver = final || (ready == fresh.count && audioEnd - (fresh.last?.end ?? 0) >= Self.pause * 2)
        var i = 0
        take: while i < ready {
            let rest = cores[i..<ready].map { $0.lowercased() }
            var taken = 1
            var isFiller = false
            for phrase in phrases {
                if rest.starts(with: phrase) { taken = phrase.count; isFiller = true; break }
                // "you" may turn out to be "you know".
                if !final, rest.count < phrase.count, phrase.starts(with: rest) { break take }
            }
            var spoken = cores[i]
            var isFixed = false, isEntry = false
            // The punctuation of the word before, as this reading sees it.
            let markBefore = i > 0 ? Self.split(fresh[i - 1].text).mark : seenMark
            if !isFiller {
                switch vocabulary.match(tokens[i..<ready], startsSentence: text.isEmpty || Self.endsSentence(markBefore), final: isOver) {
                case .none: break
                case .partial: break take
                case .entry(let count, let text, let fixed): (taken, spoken, isFixed, isEntry) = (count, text, fixed, true)
                }
            }
            if !isFiller, !isEntry, let numbers {
                switch numbers.match(tokens[i..<ready], before: recent, final: isOver) {
                case .none: break
                case .partial: break take
                case .number(let count, let text): (taken, spoken) = (count, text)
                }
            }
            passMark(markBefore)
            if isFiller {
                if text.isEmpty || Self.endsSentence(mark) { capitalize = true }
            } else {
                append(spoken, isFixed: isFixed)
            }
            lastWasFiller = isFiller
            lastWord = fresh[i + taken - 1]
            seenMark = Self.split(fresh[i + taken - 1].text).mark
            recent = (recent + cores[i..<i + taken]).suffix(4)
            i += taken
        }
        previous = Array(keys[i...])
        if final {
            passMark(fresh.last.map { Self.split($0.text).mark } ?? seenMark)
            if !text.isEmpty { text += mark == "," ? "" : mark }
            mark = ""
        }
        return String(text.dropFirst(offset))
    }

    private mutating func append(_ core: String, isFixed: Bool) {
        guard !core.isEmpty else { return }
        if !text.isEmpty { text += mark + " " }
        isFirstInSentence = text.isEmpty || Self.endsSentence(mark)
        text += capitalize && !isFixed ? core.prefix(1).uppercased() + core.dropFirst() : core
        capitalize = false
        mark = ""
    }

    /// After a filler the end of a sentence counts: "done, um." is "done." Commas on both sides only
    /// set the filler apart: "and, um, then" is "and then". They stay after an opening word: "So, um, I".
    private mutating func passMark(_ new: String) {
        if !lastWasFiller {
            mark = new
        } else if Self.endsSentence(new), !Self.endsSentence(mark) {
            mark = new
        } else if new == ",", mark == ",", !isFirstInSentence {
            mark = ""
        }
    }

    /// Where the words after the last finished one begin. Times move between readings, most of all for
    /// the newest words, so the place is found by the words themselves: the spot near the old time that
    /// agrees with most of the finished words. The model may have changed its mind about the last one or
    /// two of them since; those count as finished all the same.
    private func firstNewIndex(in words: [LiveWord], _ vocabulary: Vocabulary) -> Int {
        guard let lastWord else { return 0 }
        let cores = words.map { Self.split($0.text).core }
        let keys = cores.map(NumberWords.key)
        for changed in 0...2 {
            let heard = recent.dropLast(changed), known = heard.map(NumberWords.key)
            guard !known.isEmpty else { break }
            func agreeing(_ i: Int) -> Int {
                var a = i + 1, b = known.count
                while a > 0, b > 0 {
                    if keys[a - 1] == known[b - 1] {
                        (a, b) = (a - 1, b - 1)
                    } else if let same = vocabulary.sameEntry(endOf: cores[..<a], and: heard[..<b]) {
                        (a, b) = (a - same.a, b - same.b)
                    } else { break }
                }
                return known.count - b
            }
            func distance(_ i: Int) -> Double { abs(words[min(i + changed, words.count - 1)].start - lastWord.start) }
            let best = words.indices
                .filter { i in
                    let n = agreeing(i)
                    // One word alone may be another one that is just the same, unless it is where it was
                    // or the reading begins with it.
                    return n >= min(2, known.count) && distance(i) < 1.2 || changed == 0 && n == 1 && (distance(i) < 0.3 || i == 0 && distance(i) < 1.2)
                }
                .max { (agreeing($0), -distance($0)) < (agreeing($1), -distance($1)) }
            guard let best else { continue }
            var next = min(best + 1 + changed, words.count)
            // Two words may have become a single name: "Zef Erix" is now "Zephyrix", and what follows is new.
            if changed == 2, next == best + 3, vocabulary.contains(cores[best + 1]), words[next - 1].start >= lastWord.end { next -= 1 }
            // One word may have become two: "Remarch" is now "Ray March", and the second was spoken then, too.
            while changed > 0, next < words.count, (words[next].start + words[next].end) / 2 < lastWord.end { next += 1 }
            return next
        }
        return words.firstIndex { ($0.start + $0.end) / 2 > lastWord.end } ?? words.count
    }

    static func endsSentence(_ mark: String) -> Bool { mark.contains { ".!?…".contains($0) } }

    /// "Safari," is "Safari" and ",".
    static func split(_ word: String) -> (core: String, mark: String) {
        var core = Substring(word)
        while let last = core.unicodeScalars.last, marks.contains(last) { core.unicodeScalars.removeLast() }
        return (String(core), String(word[core.endIndex...]))
    }
}
