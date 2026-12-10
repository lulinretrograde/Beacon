import AppKit
import BeaconCore

/// A small window with the filler words as tokens: type one and press Return to add it, delete it
/// to remove it. Every change is saved at once.
@MainActor
final class FillerWordsWindow: NSObject, NSTokenFieldDelegate {
    private let window: NSPanel
    private let field = NSTokenField()

    override init() {
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 230),
                         styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: true)
        super.init()
        window.title = "Filler Words"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating

        let info = NSTextField(wrappingLabelWithString:
            "Beacon takes these out of what you dictate. Type a word or phrase and press Return to add it.")
        info.textColor = .secondaryLabelColor
        field.delegate = self
        field.tokenizingCharacterSet = CharacterSet(charactersIn: ",\n")
        field.completionDelay = .infinity
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        let reset = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaults))
        let done = NSButton(title: "Done", target: self, action: #selector(close))

        let content = NSView()
        for view in [info, field, reset, done] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            info.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            info.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            info.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            field.topAnchor.constraint(equalTo: info.bottomAnchor, constant: 12),
            field.leadingAnchor.constraint(equalTo: info.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: info.trailingAnchor),
            field.heightAnchor.constraint(equalToConstant: 96),
            content.widthAnchor.constraint(equalToConstant: 420),
            field.bottomAnchor.constraint(equalTo: done.topAnchor, constant: -12),
            reset.leadingAnchor.constraint(equalTo: info.leadingAnchor),
            reset.centerYAnchor.constraint(equalTo: done.centerYAnchor),
            done.trailingAnchor.constraint(equalTo: info.trailingAnchor),
            done.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    func show() {
        field.objectValue = FillerWords.load().words
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: field.currentEditor()?.string.utf16.count ?? 0, length: 0)
    }

    func controlTextDidChange(_ notification: Notification) { save() }
    func controlTextDidEndEditing(_ notification: Notification) { save() }

    private func save() {
        let words = (field.objectValue as? [Any] ?? []).compactMap { $0 as? String }
        do { try FillerWords(words).save() } catch { NSLog("Beacon: filler words: \(error)") }
    }

    @objc private func restoreDefaults() {
        window.makeFirstResponder(nil)
        field.objectValue = FillerWords.standard.words
        save()
    }

    @objc private func close() {
        window.makeFirstResponder(nil) // ends editing, which saves
        window.close()
    }
}
