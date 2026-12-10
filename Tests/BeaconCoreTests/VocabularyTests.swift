import Testing
@testable import BeaconCore

struct VocabularyTests {
    private let list = Vocabulary(["SwiftUI", "Raymarch", "iPhone", "Müller-Lüdenscheid", "kubernetes", "New York Times"])

    @Test func joinsAndSpells() {
        #expect(list.apply(to: "I use swift ui and ray march.") == "I use SwiftUI and Raymarch.")
        #expect(list.apply(to: "Swift-UI, SWIFTUI or swiftui?") == "SwiftUI, SwiftUI or SwiftUI?")
        #expect(list.apply(to: "Herr müller lüdenscheid kommt.") == "Herr Müller-Lüdenscheid kommt.")
        #expect(list.apply(to: "the new york times wrote") == "the New York Times wrote")
    }

    @Test func wholeWordsOnly() {
        for text in ["a swift uint", "swiftuis", "array march", "ray marching", "the swift bird"] { #expect(list.apply(to: text) == text) }
    }

    @Test func punctuationInsideMeansSeparateWords() {
        #expect(list.apply(to: "It was swift. UI is hard.") == "It was swift. UI is hard.")
        #expect(list.apply(to: "swift, ui") == "swift, ui")
        #expect(list.apply(to: "Try swift ui!") == "Try SwiftUI!")
    }

    @Test func capitalsWhereASentenceStarts() {
        #expect(list.apply(to: "Kubernetes runs. Kubernetes is Kubernetes.") == "Kubernetes runs. Kubernetes is kubernetes.")
        #expect(list.apply(to: "IPhone or I phone. Iphone!") == "iPhone or iPhone. iPhone!")
    }

    @Test func longerEntriesWin() {
        let list = Vocabulary(["swift", "SwiftUI"])
        #expect(list.apply(to: "Use Swift UI, not Swift.") == "Use SwiftUI, not swift.")
        #expect(list.match([.init(core: "Swift", mark: "")], final: false) == .partial)
    }

    @Test func anEmptyListChangesNothing() {
        let text = " Swift  UI,\n ray march "
        #expect(Vocabulary([]).apply(to: text) == text)
        #expect(Vocabulary(["", " ", "-"]).apply(to: text) == text)
        #expect(Vocabulary(["Yahoo!"]).apply(to: "ask yahoo.") == "ask Yahoo!.")
    }

    @Test func entriesMadeOfNumbersStay() {
        let list = Vocabulary(["Seven Eleven", "Web3"])
        #expect(NumberWords.digits(in: list.apply(to: "At seven eleven I bought twenty two things with web 3."), except: list)
            == "At Seven Eleven I bought 22 things with Web3.")
    }
}

struct LiveVocabularyTests {
    private let list = Vocabulary(["SwiftUI", "Raymarch", "iPhone", "New York Times"])

    private func timed(_ text: String) -> [LiveWord] {
        text.split(separator: " ").enumerated().map { LiveWord(String($1), start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.3) }
    }

    /// Every reading comes twice, so that its words settle; the last one is final.
    private func run(_ readings: [String], digits: Bool = false) -> String {
        var live = LiveTranscript(), typed = ""
        for (i, reading) in readings.enumerated() {
            let words = timed(reading), end = (words.last?.end ?? 0) + 0.3
            for final in [false, i == readings.count - 1] {
                typed += live.update(words, audioEnd: end, fillers: .standard, vocabulary: list, digits: digits, final: final)
            }
        }
        #expect(typed == live.text)
        return typed
    }

    /// The readings while `text` is being said, word by word.
    private func growing(_ text: String) -> [String] {
        let parts = text.split(separator: " ")
        return (1...parts.count).map { parts[..<$0].joined(separator: " ") }
    }

    @Test func liveAndNotLiveSpellTheSame() {
        for text in ["I use swift ui and ray march every day.", "Swift UI, then Ray March. I phone you, or iphone you.", "It was swift. UI is hard.",
                     "Read the new york times, or the new york post.", "Um, iphone is um a ray march thing.", "We have twenty two swift ui views and I phone 15.",
                     "It ends with swift", "It ends with swift ui"] {
            let plain = NumberWords.digits(in: list.apply(to: FillerWords.standard.remove(from: text)), except: list)
            #expect(run(growing(text), digits: true) == plain)
        }
    }

    @Test func theFirstHalfWaits() {
        var live = LiveTranscript()
        func say(_ text: String, _ end: Double) -> String {
            for _ in 0..<2 { _ = live.update(timed(text), audioEnd: end, fillers: .standard, vocabulary: list) }
            return live.text
        }
        #expect(say("with swift", 1.4) == "with")
        #expect(say("with swift ui", 1.9) == "with SwiftUI")
        #expect(say("with swift ui views", 2.4) == "with SwiftUI views")
    }

    @Test func aPauseGivesUpWaiting() {
        var live = LiveTranscript()
        for end in [1.4, 1.5] { _ = live.update(timed("with swift"), audioEnd: end, fillers: .standard, vocabulary: list) }
        #expect(live.text == "with")
        _ = live.update(timed("with swift"), audioEnd: 2, fillers: .standard, vocabulary: list)
        #expect(live.text == "with swift")
        _ = live.update(timed("with swift ui"), audioEnd: 3, fillers: .standard, vocabulary: list, final: true)
        #expect(live.text == "with swift ui")
    }

    @Test func aDifferentNextWordEndsTheWait() {
        #expect(run(["a swift", "a swift bird", "a swift bird flies"]) == "a swift bird flies")
    }

    @Test func splitDifferentlyInTheNextReading() {
        func words(_ list: [(String, Double)]) -> [LiveWord] { list.map { LiveWord($0.0, start: $0.1, end: $0.1 + 0.2) } }
        let apart = [("I", 0.0), ("like", 0.5), ("swift", 1.0), ("ui", 1.3)], joined = [("I", 0.0), ("like", 0.5), ("SwiftUI", 1.0)]
        let more = [("views", 1.8), ("a", 2.1), ("lot.", 2.4)]
        for (first, second) in [(apart, joined), (joined, apart)] {
            var live = LiveTranscript()
            for _ in 0..<2 { _ = live.update(words(first), audioEnd: 2.1, fillers: .standard, vocabulary: list) }
            #expect(live.text == "I like SwiftUI")
            for _ in 0..<2 { _ = live.update(words(second + more), audioEnd: 2.7, fillers: .standard, vocabulary: list) }
            _ = live.update(words(second + more), audioEnd: 2.7, fillers: .standard, vocabulary: list, final: true)
            #expect(live.text == "I like SwiftUI views a lot.")
        }
    }
}
