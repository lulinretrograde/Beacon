import Foundation

/// Words in a reading that should be a name or term instead.
public struct WordCorrection: Equatable, Sendable {
    public var range: Range<Int>
    public var text: String

    public init(_ range: Range<Int>, _ text: String) { self.range = range; self.text = text }

    /// Each corrected group of words becomes one word with their time and the punctuation after them.
    public static func apply(_ corrections: [WordCorrection], to words: [LiveWord]) -> [LiveWord] {
        var out: [LiveWord] = [], i = 0
        for correction in corrections.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            let range = correction.range
            guard !range.isEmpty, range.lowerBound >= i, range.upperBound <= words.count else { continue }
            out += words[i..<range.lowerBound]
            let last = words[range.upperBound - 1]
            out.append(LiveWord(correction.text + LiveTranscript.split(last.text).mark, start: words[range.lowerBound].start, end: last.end))
            i = range.upperBound
        }
        return out + words[i...]
    }
}
