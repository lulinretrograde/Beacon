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
    public mutating func update(_ words: [LiveWord], audioEnd: Double, fillers: FillerWords, final: Bool = false) -> String {
        let before = text.endIndex
        let offset = text.distance(from: text.startIndex, to: before)
        let next = firstNewIndex(in: words)
        let fresh = Array(words[next...])
        if next > 0, lastWord != nil {
            lastWord = words[next - 1] // its time gets more exact with what follows
            seenMark = Self.split(words[next - 1].text).mark
        }
        let cores = fresh.map { Self.split($0.text).core }

        var ready = fresh.count
        if !final {
            ready = zip(cores, previous).prefix { $0 == $1 }.count
            ready = min(ready, fresh.prefix { audioEnd - $0.end >= Self.edge }.count)
            if ready == fresh.count, let last = fresh.last, audioEnd - last.end < Self.pause { ready -= 1 }
            ready = max(0, ready)
        }

        let phrases = fillers.phrases(in: words.map(\.text).joined(separator: " "))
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
            // The punctuation of the word before, as this reading sees it.
            passMark(i > 0 ? Self.split(fresh[i - 1].text).mark : seenMark)
            if isFiller {
                if text.isEmpty || Self.endsSentence(mark) { capitalize = true }
            } else {
                append(cores[i])
            }
            lastWasFiller = isFiller
            lastWord = fresh[i + taken - 1]
            seenMark = Self.split(fresh[i + taken - 1].text).mark
            recent = (recent + rest.prefix(taken)).suffix(4)
            i += taken
        }
        previous = Array(cores[i...])
        if final {
            passMark(fresh.last.map { Self.split($0.text).mark } ?? seenMark)
            if !text.isEmpty { text += mark == "," ? "" : mark }
            mark = ""
        }
        return String(text.dropFirst(offset))
    }

    private mutating func append(_ core: String) {
        guard !core.isEmpty else { return }
        if !text.isEmpty { text += mark + " " }
        isFirstInSentence = text.isEmpty || Self.endsSentence(mark)
        text += capitalize ? core.prefix(1).uppercased() + core.dropFirst() : core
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
    /// agrees with most of the finished words.
    private func firstNewIndex(in words: [LiveWord]) -> Int {
        guard let lastWord else { return 0 }
        let cores = words.map { Self.split($0.text).core.lowercased() }
        func agreeing(_ i: Int) -> Int { zip(cores[...i].reversed(), recent.reversed()).prefix { $0 == $1 }.count }
        func distance(_ i: Int) -> Double { abs(words[i].start - lastWord.start) }
        let best = words.indices.filter { agreeing($0) > 0 && distance($0) < 1.2 }
            .max { (agreeing($0), -distance($0)) < (agreeing($1), -distance($1)) }
        if let best { return best + 1 }
        return words.firstIndex { ($0.start + $0.end) / 2 > lastWord.end } ?? words.count
    }

    private static func endsSentence(_ mark: String) -> Bool { mark.contains { ".!?…".contains($0) } }

    /// "Safari," is "Safari" and ",".
    private static func split(_ word: String) -> (core: String, mark: String) {
        var core = Substring(word)
        while let last = core.unicodeScalars.last, marks.contains(last) { core.unicodeScalars.removeLast() }
        return (String(core), String(word[core.endIndex...]))
    }
}
