import AppKit
import BeaconCore
import FluidAudio
import NaturalLanguage

/// Corrects words that only sound like one in the vocabulary: "Torvenik" is "Torvanix". A second, small
/// model listens for each entry where the first one wrote something similar.
actor VocabularyBooster {
    private static let variant = CtcModelVariant.ctc110m
    /// The package recommends a weight of 0 for dictation, which finds few made-up names. A higher one finds
    /// most, but also puts them in place of everyday words; those are sorted out with the spell checker.
    private static let thresholds = VocabularyBoostingSession.Thresholds(cbw: 3, minSimilarity: 0.6)

    private var models: CtcModels?
    private var session: (words: [String], booster: VocabularyBoostingSession)?
    private var wanted: [String] = []

    static var isDownloaded: Bool { CtcModels.modelsExist(at: CtcModels.defaultCacheDirectory(for: variant)) }

    /// Fetches the model (about 100 MB); `progress` gets the fraction done, on any thread.
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await CtcModels.download(variant: variant) { progress($0.fractionCompleted) }
    }

    /// Gets ready for `words`, if that isn't done already. Without the model, or until it is loaded,
    /// nothing is corrected.
    func use(_ words: [String]) async throws {
        wanted = words
        guard !words.isEmpty else { session = nil; return }
        guard session?.words != words, Self.isDownloaded else { return }
        let models: CtcModels
        if let loaded = self.models { models = loaded } else { models = try await CtcModels.downloadAndLoad(variant: Self.variant) }
        self.models = models
        let booster = try await VocabularyBoostingSession(
            vocabulary: CustomVocabularyContext(terms: words.map { CustomVocabularyTerm(text: $0) }), ctcModels: models, thresholds: Self.thresholds)
        // The list may have changed again in the meantime.
        if wanted == words { session = (words, booster) }
    }

    /// What to change in the words of `result`, which came from `samples`.
    func corrections(for result: ASRResult, samples: [Float]) async -> [WordCorrection] {
        guard let booster = session?.booster, let timings = result.tokenTimings,
              booster.hasCTCRescoringCandidates(text: result.text, tokenTimings: timings),
              let output = await booster.rescore(text: result.text, tokenTimings: timings, audioSamples: samples), output.wasModified else { return [] }
        let found = output.replacements.compactMap { replacement in
            replacement.shouldReplace ? replacement.wordRange.flatMap { range in replacement.replacementWord.map { WordCorrection(range, $0) } } : nil
        }
        let words = buildWordTimings(from: timings).map(\.word)
        return await Self.withoutRealWords(found, words: words)
    }

    /// Where the dictionary knows every word, it was probably meant: "summer" isn't "Lumora".
    @MainActor
    private static func withoutRealWords(_ corrections: [WordCorrection], words: [String]) -> [WordCorrection] {
        guard !corrections.isEmpty else { return [] }
        let checker = NSSpellChecker.shared
        var languages = ["en", "de"]
        if let spoken = NLLanguageRecognizer.dominantLanguage(for: words.joined(separator: " "))?.rawValue,
           !languages.contains(spoken), checker.availableLanguages.contains(spoken) { languages.append(spoken) }
        func isReal(_ word: String) -> Bool {
            let word = word.trimmingCharacters(in: .punctuationCharacters)
            return languages.contains { language in
                [word, word.lowercased(), word.capitalized].contains {
                    checker.checkSpelling(of: $0, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
                        .location == NSNotFound
                }
            }
        }
        return corrections.filter { $0.range.upperBound <= words.count && !words[$0.range].allSatisfy(isReal) }
    }
}
