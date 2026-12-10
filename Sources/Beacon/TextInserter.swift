import AppKit
import ApplicationServices

/// Puts text into the app in front by pasting it, then restores what was on the clipboard.
@MainActor
enum TextInserter {
    /// Whether macOS lets Beacon press ⌘V for you.
    static var isAllowed: Bool { CGPreflightPostEventAccess() || AXIsProcessTrusted() }

    /// Asks for the permission and opens its page in System Settings. Since macOS 27.3 that page is
    /// "System & App Protection Override"; the Accessibility list only takes assistive apps.
    static func requestPermission() {
        CGRequestPostEventAccess()
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Returns false when pasting isn't allowed; the text is then left on the clipboard.
    static func insert(_ text: String) -> Bool {
        let board = NSPasteboard.general
        guard isAllowed else {
            copy(text)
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
