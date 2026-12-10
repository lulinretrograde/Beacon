import Testing
@testable import BeaconCore

struct FuzzyMatcherTests {
    let apps = ["Safari", "Safe Exam Browser", "System Settings", "System Information", "Visual Studio Code",
                "Photo Booth", "Preview", "Terminal", "Notes", "Activity Monitor"]

    func top(_ q: String) -> String? { FuzzyMatcher.rank(q, apps, name: { $0 }).first }

    @Test func prefixBeatsLongerPrefix() { #expect(top("saf") == "Safari") }
    @Test func multiWordQuery() { #expect(top("sys set") == "System Settings") }
    @Test func runTogetherWords() { #expect(top("sysset") == "System Settings") }
    @Test func acronym() { #expect(top("vsc") == "Visual Studio Code") }
    @Test func camelCaseWords() { #expect(FuzzyMatcher.words(of: "PhotoBooth") == ["photo", "booth"]) }
    @Test func substring() { #expect(top("rminal") == "Terminal") }
    @Test func subsequence() { #expect(top("actmon") == "Activity Monitor") }
    @Test func noMatch() { #expect(FuzzyMatcher.score("xyzzy", "Safari") == nil) }
    @Test func caseInsensitiveExact() { #expect(FuzzyMatcher.score("NOTES", "Notes") == FuzzyMatcher.exact) }

    @Test func tiersOrdered() {
        let exact = FuzzyMatcher.score("notes", "Notes")!
        let prefix = FuzzyMatcher.score("not", "Notes")!
        let words = FuzzyMatcher.score("ps", "Photo Booth Studio")! // not a prefix match
        let sub = FuzzyMatcher.score("ote", "Notes")!
        let seq = FuzzyMatcher.score("nts", "Notes")!
        let any = FuzzyMatcher.score("booth photo", "Photo Booth")!
        #expect(exact > prefix && prefix > words && words > sub && sub > seq && seq > any)
    }

    @Test func boostCannotJumpTier() {
        // The most a usage boost can add (899) must not lift a substring match above a prefix match.
        // The same goes for every other tier and the one above it.
        let tiers = [FuzzyMatcher.anyOrder, FuzzyMatcher.subsequence, FuzzyMatcher.substring,
                     FuzzyMatcher.wordStarts, FuzzyMatcher.prefix]
        for (lower, higher) in zip(tiers, tiers.dropFirst()) { #expect(lower + 899 < higher - 99) }
        #expect(FuzzyMatcher.prefix + 899 < FuzzyMatcher.exact)
    }

    @Test func wordsInAnyOrder() {
        #expect(top("code visual") == "Visual Studio Code")
        #expect(top("settings sys") == "System Settings")
        #expect(FuzzyMatcher.score("code code", "Visual Studio Code") == nil)
        #expect(FuzzyMatcher.score("code isual", "Visual Studio Code") == nil)
        // "s" may not take the only word that "se" fits.
        #expect(FuzzyMatcher.matchesAnyOrder("s se", ["settings", "sync"]))
    }
}
