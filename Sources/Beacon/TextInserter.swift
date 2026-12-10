import AppKit
import ApplicationServices

/// Puts text into the app in front by pasting it, then restores what was on the clipboard.
@MainActor
enum TextInserter {
    /// Returns false when macOS doesn't let Beacon press keys yet. It then asks for the permission
    /// and leaves the text on the clipboard.
    static func insert(_ text: String) -> Bool {
        let board = NSPasteboard.general
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(prompt) else {
            board.clearContents()
            board.setString(text, forType: .string)
            return false
        }

        let saved = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep it (nspasteboard.org).
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let ours = board.changeCount

        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down) // v
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }

        // Apps read the clipboard some time after the key press.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard board.changeCount == ours else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        return true
    }
}
