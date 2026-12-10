import Foundation

public enum DictatedText {
    /// Speech models write sentences ("Open Safari."); a search wants only the words.
    public static func searchQuery(from text: String) -> String {
        let ending = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:!?…"))
        var s = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        while let last = s.unicodeScalars.last, ending.contains(last) { s.unicodeScalars.removeLast() }
        return String(s)
    }
}
