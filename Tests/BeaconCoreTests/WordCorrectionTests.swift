import Testing
@testable import BeaconCore

struct WordCorrectionTests {
    private let words = [LiveWord("Zef", start: 0, end: 0.2), LiveWord("Erix,", start: 0.3, end: 0.5), LiveWord("and", start: 0.6, end: 0.7),
                         LiveWord("Torvenik.", start: 0.8, end: 1.2)]

    @Test func wordsBecomeOneWithTheirTimeAndPunctuation() {
        let new = WordCorrection.apply([.init(3..<4, "Torvanix"), .init(0..<2, "Zephyrix")], to: words)
        #expect(new == [LiveWord("Zephyrix,", start: 0, end: 0.5), words[2], LiveWord("Torvanix.", start: 0.8, end: 1.2)])
    }

    @Test func whatDoesNotFitIsLeftOut() {
        #expect(WordCorrection.apply([], to: words) == words)
        #expect(WordCorrection.apply([.init(3..<5, "x"), .init(1..<1, "y")], to: words) == words)
        #expect(WordCorrection.apply([.init(0..<2, "A"), .init(1..<3, "B")], to: words).map(\.text) == ["A,", "and", "Torvenik."])
    }

    /// The correction may come and go between readings, and joins two words.
    @Test func liveTypingCopesWithAWordThatIsCorrectedLater() {
        let vocabulary = Vocabulary(["Zephyrix"])
        let before = [LiveWord("hey", start: 0, end: 0.2), LiveWord("there", start: 0.3, end: 0.5)]
        let heard = before + [LiveWord("Zef", start: 1, end: 1.2), LiveWord("Erix", start: 1.2, end: 1.5)]
        let fixed = WordCorrection.apply([.init(2..<4, "Zephyrix")], to: heard)
        let more = [LiveWord("called", start: 1.7, end: 2), LiveWord("today.", start: 2.1, end: 2.4)]
        for (first, second, text) in [(fixed, heard, "hey there Zephyrix called today."), (heard, fixed, "hey there Zef Erix called today.")] {
            var live = LiveTranscript()
            for _ in 0..<2 { _ = live.update(first, audioEnd: 2.1, fillers: .standard, vocabulary: vocabulary) }
            for final in [false, false, true] { _ = live.update(second + more, audioEnd: 2.7, fillers: .standard, vocabulary: vocabulary, final: final) }
            #expect(live.text == text)
        }
    }
}
