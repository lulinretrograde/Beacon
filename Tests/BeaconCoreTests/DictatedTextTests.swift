import Testing
@testable import BeaconCore

struct DictatedTextTests {
    @Test func searchQueryDropsSentenceEnding() {
        #expect(DictatedText.searchQuery(from: " System Settings. ") == "System Settings")
        #expect(DictatedText.searchQuery(from: "Safari?!") == "Safari")
    }

    @Test func searchQueryKeepsInnerPunctuation() {
        #expect(DictatedText.searchQuery(from: "draw.io") == "draw.io")
        #expect(DictatedText.searchQuery(from: "...") == "")
    }
}
