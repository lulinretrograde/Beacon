import AppKit
import BeaconCore

/// A small window with the filler words as tokens: type one and press Return to add it, delete it
/// to remove it. Every change is saved at once.
@MainActor
final class FillerWordsWindow: NSObject, NSTokenFieldDelegate {
    private let field = NSTokenField()
    private var panel: SpellPanel?

    func show(look: SpellLook) {
        panel?.close()
        let a = look.theme.config
        field.delegate = self
        field.tokenizingCharacterSet = CharacterSet(charactersIn: ",\n")
        field.completionDelay = .infinity
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = look.theme.footerFont
        field.textColor = a.foreground.nsColor
        field.objectValue = FillerWords.load().words

        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 8
        box.layer?.borderWidth = 1
        box.layer?.borderColor = look.effect.glow.withAlphaComponent(0.5).cgColor
        box.layer?.backgroundColor = look.effect.glow.withAlphaComponent(0.06).cgColor
        field.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -8),
            field.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            field.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            field.heightAnchor.constraint(equalToConstant: 96),
        ])

        let panel = SpellPanel(
            title: "Filler Words",
            text: "Beacon leaves these out of what you dictate. Type a word or phrase and press Return to add it.",
            look: look, content: box,
            actions: [.init(title: "Done") { [weak self] in self?.save() },
                      .init(title: "Restore Defaults") { [weak self] in self?.restoreDefaults(look) }],
            lastIsCancel: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        self.panel = panel
        panel.present()
        panel.makeFirstResponder(field)
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0) }
    }

    func controlTextDidChange(_ notification: Notification) { save() }
    func controlTextDidEndEditing(_ notification: Notification) { save() }

    private func save() {
        let words = (field.objectValue as? [Any] ?? []).compactMap { $0 as? String }
        do { try FillerWords(words).save() } catch { NSLog("Beacon: filler words: \(error)") }
    }

    private func restoreDefaults(_ look: SpellLook) {
        do { try FillerWords.standard.save() } catch { NSLog("Beacon: filler words: \(error)") }
        show(look: look)
    }
}
