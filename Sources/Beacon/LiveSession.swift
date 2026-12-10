import BeaconCore
import Foundation

/// Reads a growing recording again and again and hands out the words that are settled.
struct LiveSession {
    private static let rate = 16_000
    /// The model takes 15 s at a time; staying below that keeps every reading equally fast.
    private static let longest = 12.0
    /// What stays in front of the newest words, so that the model has some context.
    private static let context = 3.0

    private(set) var transcript = LiveTranscript()
    /// The sample the next reading starts at.
    private(set) var offset = 0
    private var read = 0

    /// `audio` is everything recorded from `offset` on. Returns the text to add.
    mutating func step(_ audio: [Float], transcriber: Transcriber, fillers: FillerWords, vocabulary: Vocabulary,
                       digits: Bool, final: Bool = false) async throws -> String {
        let total = offset + audio.count
        guard final || total - read >= Self.rate / 5 else { return "" }
        read = total
        let start = Double(offset) / Double(Self.rate), end = Double(total) / Double(Self.rate)
        // The model needs 0.3 s; less is an accidental press.
        let words = audio.count < Self.rate * 3 / 10 ? [] : try await transcriber.words(audio).map {
            LiveWord($0.text, start: $0.start + start, end: $0.end + start)
        }
        let text = transcript.update(words, audioEnd: end, fillers: fillers, vocabulary: vocabulary, digits: digits, final: final)

        if end - start > Self.longest {
            // Cut where a finished word begins; in silence anywhere will do.
            let done = transcript.lastWord?.end ?? 0
            let settled = words.filter { $0.end <= done }
            let latest = (words.first { $0.end > done }?.start ?? end) - Self.context
            let cut = settled.last { $0.start <= latest }.map { $0.start - 0.1 } ?? (settled.count == words.count ? latest : start)
            offset = max(offset, Int(min(cut, latest) * Double(Self.rate)))
        }
        return text
    }
}
