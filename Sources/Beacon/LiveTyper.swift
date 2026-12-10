import AppKit

/// Types text into the app that was in front when dictation began. Words that come while another app
/// is in front wait until it is back, so they never land in the wrong window.
@MainActor
final class LiveTyper {
    private let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
    /// What is still to be typed.
    private(set) var waiting = ""

    func type(_ text: String) {
        waiting += text
        guard !waiting.isEmpty, NSWorkspace.shared.frontmostApplication?.processIdentifier == target else { return }
        let source = CGEventSource(stateID: .privateState)
        var units = Array(waiting.utf16)[...]
        waiting = ""
        while !units.isEmpty {
            // An event carries up to 20 units; a pair that makes up one character stays together.
            var chunk = units.prefix(20)
            if let last = chunk.last, UTF16.isLeadSurrogate(last), chunk.count > 1 { chunk = chunk.dropLast() }
            units = units.dropFirst(chunk.count)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: Array(chunk))
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
