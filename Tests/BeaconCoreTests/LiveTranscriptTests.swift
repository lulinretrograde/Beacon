import Testing
@testable import BeaconCore

struct LiveTranscriptTests {
    /// Words half a second apart, each 0.3 s long.
    private func words(_ text: String, from start: Double = 0) -> [LiveWord] {
        text.split(separator: " ").enumerated().map {
            LiveWord(String($1), start: start + Double($0) * 0.5, end: start + Double($0) * 0.5 + 0.3)
        }
    }

    /// Feeds readings one after the other, the last one as final; returns what each added.
    private func run(_ readings: [String], fillers: FillerWords = .standard) -> (steps: [String], text: String) {
        var live = LiveTranscript()
        let steps = readings.enumerated().map { i, reading in
            let w = words(reading)
            return live.update(w, audioEnd: (w.last?.end ?? 0) + 0.1, fillers: fillers, final: i == readings.count - 1)
        }
        #expect(steps.joined() == live.text)
        return (steps, live.text)
    }

    @Test func wordsComeOutWhenTwoReadingsAgree() {
        let r = run(["open", "open the", "open the calendar", "open the calendar now", "open the calendar now."])
        #expect(r.steps == ["", "open", " the", " calendar", " now."])
    }

    @Test func aChangedMindIsNotTyped() {
        let r = run(["I scream", "I scream for", "ice cream for you", "ice cream for you.", "ice cream for you."])
        #expect(!r.steps[2].contains("scream "))
        #expect(r.text.hasSuffix("for you."))
    }

    @Test func punctuationFollowsTheLatestReading() {
        let r = run(["I went home.", "I went home. And", "I went home and slept", "I went home and slept well", "I went home and slept well."])
        #expect(r.text == "I went home and slept well.")
    }

    @Test func aPauseFinishesTheLastWord() {
        var live = LiveTranscript()
        let w = words("hello there.")
        _ = live.update(w, audioEnd: 0.9, fillers: .standard)
        #expect(live.update(w, audioEnd: 0.9, fillers: .standard) == "hello")
        #expect(live.update(w, audioEnd: 1.6, fillers: .standard) == " there")
        #expect(live.update(w, audioEnd: 1.8, fillers: .standard) == "")
        #expect(live.update(w, audioEnd: 1.8, fillers: .standard, final: true) == ".")
    }

    @Test func fillersNeverComeOut() {
        let all = "Um, so, um, I think the uh calendar is done, um."
        let parts = all.split(separator: " ")
        let r = run((1...parts.count).map { parts[..<$0].joined(separator: " ") } + [all])
        #expect(r.text == "So, I think the calendar is done.")
        #expect(!r.steps.contains { $0.lowercased().contains("um") || $0.contains("uh") })
    }

    @Test func fillerPhrasesWaitForTheirEnd() {
        let fillers = FillerWords(["you know"])
        let all = "it is you know good when you see it."
        let parts = all.split(separator: " ")
        let r = run((1...parts.count).map { parts[..<$0].joined(separator: " ") } + [all], fillers: fillers)
        #expect(r.text == "it is good when you see it.")
    }

    @Test func movedTimesDoNotRepeatWords() {
        var live = LiveTranscript()
        let a = words("one two three four")
        _ = live.update(a, audioEnd: 2, fillers: .standard)
        _ = live.update(a, audioEnd: 2, fillers: .standard)
        #expect(live.text == "one two three")
        // The recording was cut: the first word is gone, and everything moved a little.
        let b = words("two three four five", from: 0.62)
        _ = live.update(b, audioEnd: 2.5, fillers: .standard)
        _ = live.update(b, audioEnd: 2.5, fillers: .standard, final: true)
        #expect(live.text == "one two three four five")
    }

    @Test func aWordWhoseTimeMovedIsNotRepeated() {
        var live = LiveTranscript()
        let a = [LiveWord("a", start: 1, end: 1.1), LiveWord("long", start: 1.1, end: 1.2), LiveWord("time", start: 1.3, end: 1.4)]
        _ = live.update(a, audioEnd: 1.5, fillers: .standard)
        _ = live.update(a, audioEnd: 1.5, fillers: .standard)
        let b = [LiveWord("a", start: 1, end: 1.1), LiveWord("long", start: 1.7, end: 2), LiveWord("time.", start: 2, end: 2.3)]
        _ = live.update(b, audioEnd: 2.4, fillers: .standard)
        _ = live.update(b, audioEnd: 2.4, fillers: .standard, final: true)
        #expect(live.text == "a long time.")
    }

    @Test func realRepetitionsStay() {
        #expect(run(["it is very", "it is very very", "it is very very good", "it is very very good.", "it is very very good."]).text
            == "it is very very good.")
    }

    @Test func fullStopSurvivesACutDuringSilence() {
        var live = LiveTranscript()
        let a = words("a long time.")
        _ = live.update(a, audioEnd: 2, fillers: .standard)
        _ = live.update(a, audioEnd: 3, fillers: .standard)
        _ = live.update([], audioEnd: 8, fillers: .standard)
        _ = live.update(words("Do you?", from: 9), audioEnd: 10, fillers: .standard, final: true)
        #expect(live.text == "a long time. Do you?")
    }

    @Test func guessesAtTheEdgeAreNotTyped() {
        var live = LiveTranscript()
        func reading(_ guess: [String], at end: Double) -> [LiveWord] {
            words("do you want") + guess.map { LiveWord($0, start: end - 0.1, end: end - 0.04) }
        }
        _ = live.update(reading(["to", "be", "a"], at: 1.7), audioEnd: 1.7, fillers: .standard)
        _ = live.update(reading(["to", "be", "a", "little"], at: 1.9), audioEnd: 1.9, fillers: .standard)
        #expect(live.text == "do you want")
    }

    @Test func numbersTheModelRewrites() {
        func timed(_ words: [String]) -> [LiveWord] {
            words.enumerated().map { LiveWord($1, start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.3) }
        }
        var live = LiveTranscript()
        for reading in [["eins,", "zwei,", "drei."], ["eins,", "zwei,", "drei,", "vier."], ["eins,", "zwei,", "drei,", "vier,", "das"],
                        ["1,", "2,", "3,", "4,", "das", "sind"], ["1,", "2,", "3,", "4,", "das", "sind", "3."],
                        ["1,", "2,", "3,", "4,", "das", "sind", "3,5", "Prozent."]] {
            let words = timed(reading)
            _ = live.update(words, audioEnd: words.last!.end + 0.1, fillers: .standard, digits: true)
        }
        let last = timed(["1,", "2,", "3,", "4,", "das", "sind", "3,5", "Prozent."])
        _ = live.update(last, audioEnd: 4, fillers: .standard, digits: true, final: true)
        #expect(live.text == "1, 2, 3, 4, das sind 3,5 Prozent.")
    }

    @Test func aWordThatChangesAfterwardsRepeatsNothing() {
        var live = LiveTranscript()
        for _ in 0..<2 { _ = live.update(words("to the computer all the time"), audioEnd: 2.7, fillers: .standard) }
        #expect(live.text == "to the computer all the")
        for _ in 0..<2 { _ = live.update(words("to the computer all this time now"), audioEnd: 3.2, fillers: .standard) }
        #expect(live.text == "to the computer all the time")
    }

    @Test func aWordThatBecomesTwoRepeatsNothing() {
        var live = LiveTranscript()
        let before = [LiveWord("und", start: 2.5, end: 2.6), LiveWord("danach", start: 2.6, end: 2.9), LiveWord("Remarch", start: 3, end: 3.7)]
        let after = before.dropLast() + [LiveWord("Ray", start: 3, end: 3.3), LiveWord("March", start: 3.4, end: 3.8)]
        let last = LiveWord("ausprobiert.", start: 3.8, end: 4.7)
        for _ in 0..<2 { _ = live.update(before + [last], audioEnd: 4.8, fillers: .standard) }
        #expect(live.text == "und danach Remarch")
        for _ in 0..<2 { _ = live.update(after + [last], audioEnd: 4.8, fillers: .standard) }
        _ = live.update(after + [last], audioEnd: 4.8, fillers: .standard, final: true)
        #expect(live.text == "und danach Remarch ausprobiert.")
    }

    @Test func nothingSaid() {
        #expect(run(["", "", ""]).text == "")
    }
}
