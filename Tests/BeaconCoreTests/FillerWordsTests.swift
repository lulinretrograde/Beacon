import Testing
@testable import BeaconCore

struct FillerWordsTests {
    private func clean(_ text: String) -> String { FillerWords.standard.remove(from: text) }

    @Test func removesFillersAndTheirCommas() {
        #expect(clean("So, um, I think we should go.") == "So, I think we should go.")
        #expect(clean("Open the uh calendar please.") == "Open the calendar please.")
        #expect(clean("Open the, um, uh, calendar please.") == "Open the, calendar please.")
        #expect(clean("I think we are done, um.") == "I think we are done.")
    }

    @Test func startsTheSentenceWithACapital() {
        #expect(clean("Um, yeah, that works for me.") == "Yeah, that works for me.")
        #expect(clean("That is fine. Uh, let us go home now.") == "That is fine. Let us go home now.")
        #expect(clean("Um um the shortcut is great.") == "The shortcut is great.")
    }

    @Test func nothingLeft() {
        #expect(clean("Um.") == "")
        #expect(clean("Uh, um...") == "")
    }

    @Test func wholeWordsOnly() {
        #expect(clean("Uh-huh, take the umbrella to the museum.") == "Uh-huh, take the umbrella to the museum.")
    }

    @Test func textWithoutFillersIsUntouched() {
        let text = "Line one,  two spaces.\nLine two: 3.5 (ok)?"
        #expect(clean(text) == text)
    }

    @Test func keepsRealGermanWords() {
        #expect(clean("Wir treffen uns morgen um fünf Uhr am Bahnhof.") == "Wir treffen uns morgen um fünf Uhr am Bahnhof.")
        #expect(clean("Ich möchte, ähm, morgen Brötchen kaufen.") == "Ich möchte, morgen Brötchen kaufen.")
    }

    @Test func ownPhrases() {
        #expect(FillerWords(["you know", "like"]).remove(from: "It is, you know, like really good.") == "It is, really good.")
        #expect(FillerWords([]).remove(from: "Um, hello.") == "Um, hello.")
    }

    @Test func fileRoundTrip() {
        #expect(FillerWords(fileText: FillerWords.standard.fileText) == .standard)
        #expect(FillerWords(fileText: "# note\n um \n\nUM\nyou know\n").words == ["um", "you know"])
    }
}
