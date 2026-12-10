import AppKit
import BeaconCore
import CryptoKit

/// Everything around the dictation history that has to do with the screen: its password, and inserting the
/// last dictation again.
@MainActor
final class HistoryControl {
    var config: Config { didSet { history.limit = config.dictation.history } }
    let history: DictationHistory
    private let panel: LauncherPanel
    private let hud: DictationHUD
    /// One window at a time.
    private var open: SpellPanel?
    private var isPasting = false

    init(panel: LauncherPanel, hud: DictationHUD, config: Config) {
        self.panel = panel
        self.hud = hud
        self.config = config
        history = DictationHistory(limit: config.dictation.history)
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.history.lock() }
        }
    }

    // MARK: Paste last

    func pasteLast() {
        guard !isPasting else { return }
        guard let text = history.last?.text else {
            let reason = config.dictation.history == 0 ? "The dictation history is off"
                : history.state == .locked ? "Nothing dictated since Beacon started. For older ones, run \"Unlock Dictation History\""
                : "Nothing dictated yet"
            return show(reason, hideAfter: 3)
        }
        isPasting = true
        Task {
            defer { isPasting = false }
            await TextInserter.modifiersReleased()
            if panel.isKeyWindow { return panel.insert(DictatedText.searchQuery(from: text)) }
            // Run from Beacon's list, the app in front needs a moment to get its focus back.
            try? await Task.sleep(for: .milliseconds(120))
            if !TextInserter.insert(text + (config.dictation.trailingSpace ? " " : "")) { show(TextInserter.notAllowed, hideAfter: 6) }
        }
    }

    // MARK: Password

    /// Once, on the first launch with a history.
    func offerPassword() {
        let defaults = UserDefaults.standard, key = "offeredHistoryPassword"
        guard config.dictation.history > 0, config.dictation.hotkey != nil, history.state == .noPassword, !defaults.bool(forKey: key) else { return }
        askForNewPassword(dismissed: { defaults.set(true, forKey: key) })
    }

    func setPassword() {
        switch history.state {
        case .noPassword: askForNewPassword()
        case .damaged: show(HistoryKey.Failure.unsupported.localizedDescription + " Run \"Clear Dictation History\" to start again", isError: true, hideAfter: 6)
        case .locked, .unlocked: askToChangePassword()
        }
    }

    private func askForNewPassword(problem: String? = nil, dismissed: @escaping () -> Void = {}) {
        guard config.dictation.history > 0 else { return show("The dictation history is off", hideAfter: 3) }
        ask("Dictation History", """
        Beacon can keep your last \(config.dictation.history) dictations, so that none gets lost. They stay on this Mac, encrypted \
        with a password. You need it to read them, not to dictate.

        Write it down: it can't be recovered. Without one, dictations are forgotten when Beacon quits.
        """, fields: ["Password", "Repeat password"], problem: problem, action: "Set Password", cancel: "Not Now", cancelled: dismissed) { [weak self] typed in
            guard let self else { return }
            if let problem = Self.problem(typed[0], typed[1]) { return self.askForNewPassword(problem: problem, dismissed: dismissed) }
            dismissed()
            self.work({ try HistoryKey.make(password: typed[0]) }, then: { try self.history.use($0.key, $0.privateKey) },
                      done: "The password is set", failed: { self.askForNewPassword(problem: $0) })
        }
    }

    private func askToChangePassword(problem: String? = nil) {
        guard let key = history.lockedKey else { return }
        ask("Change Password", "The password of your dictation history. The dictations in it stay.", fields: ["Old password", "New password", "Repeat new password"],
            problem: problem, action: "Change Password", cancel: "Cancel") { [weak self] typed in
            guard let self else { return }
            if let problem = Self.problem(typed[1], typed[2]) { return self.askToChangePassword(problem: problem) }
            self.work({ try key.changingPassword(from: typed[0], to: typed[1]) }, then: { try self.history.use($0.key, $0.privateKey) },
                      done: "The password is changed", failed: { self.askToChangePassword(problem: $0) })
        }
    }

    func unlock(problem: String? = nil) {
        guard let key = history.lockedKey else { return setPassword() }
        guard history.state == .locked else { return show("The dictation history is already unlocked", hideAfter: 3) }
        ask("Dictation History", "Enter its password. It stays unlocked until Beacon quits or the Mac is locked.", fields: ["Password"],
            problem: problem, action: "Unlock", cancel: "Cancel") { [weak self] typed in
            guard let self else { return }
            self.work({ try key.unlock(with: typed[0]) }, then: { self.history.unlock($0) },
                      done: "The dictation history is unlocked", failed: { self.unlock(problem: $0) })
        }
    }

    func clear() {
        open?.close()
        let panel = SpellPanel(title: "Clear Dictation History?", text: "This deletes every dictation that was kept, and the password. It can't be undone.",
                               look: SpellLook(config, isError: true), actions: [
            .init(title: "Cancel"),
            .init(title: "Clear") { [weak self] in
                guard let self else { return }
                do { try self.history.clear() } catch { return self.show(error.localizedDescription, isError: true, hideAfter: 6) }
                if self.config.dictation.history > 0 { self.askForNewPassword() } else { self.show("The dictation history is cleared", hideAfter: 3) }
            },
        ], lastIsCancel: false)
        open = panel
        panel.present()
    }

    private static func problem(_ password: String, _ again: String) -> String? {
        password.isEmpty ? "Type a password." : password != again ? "The two passwords are not the same." : nil
    }

    /// Working with a password is slow on purpose, so it happens off the main thread.
    private func work<T>(_ slow: @escaping () throws -> T, then use: @escaping (T) throws -> Void, done: String, failed: @escaping (String) -> Void) {
        Task {
            do {
                try use(try await Task.detached { try slow() }.value)
                show(done, hideAfter: 3)
            } catch {
                failed(error.localizedDescription)
            }
        }
    }

    private func ask(_ title: String, _ text: String, fields names: [String], problem: String?, action: String, cancel: String,
                     cancelled: @escaping () -> Void = {}, then: @escaping ([String]) -> Void) {
        open?.close()
        let form = PasswordForm(names, problem: problem, look: SpellLook(config))
        let panel = SpellPanel(title: title, text: text, look: SpellLook(config), content: form, actions: [
            .init(title: action) { then(form.typed) },
            .init(title: cancel, run: cancelled),
        ])
        form.onReturn = { [weak panel] in
            panel?.close()
            then(form.typed)
        }
        open = panel
        panel.present()
        panel.makeFirstResponder(form.fields.first)
    }

    private func show(_ text: String, isError: Bool = false, hideAfter: TimeInterval) {
        hud.show(text, isError: isError, at: .pointer, config: config, hideAfter: hideAfter)
    }
}

/// Password fields below each other. Return goes on to the next one, and from the last one on.
final class PasswordForm: NSStackView {
    let fields: [NSSecureTextField]
    var onReturn: (() -> Void)?
    var typed: [String] { fields.map(\.stringValue) }

    init(_ names: [String], problem: String?, look: SpellLook) {
        fields = names.map { _ in NSSecureTextField() }
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8
        let a = look.theme.config
        for (field, name) in zip(fields, names) {
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = look.theme.footerFont
            field.textColor = a.foreground.nsColor
            field.placeholderAttributedString = NSAttributedString(string: name, attributes: [.font: look.theme.footerFont, .foregroundColor: a.dimmed.nsColor])
            field.setAccessibilityLabel(name)
            field.target = self
            field.action = #selector(next(_:))
            (field.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
            let box = NSView()
            box.wantsLayer = true
            box.layer?.cornerRadius = 8
            box.layer?.borderWidth = 1
            box.layer?.borderColor = look.effect.glow.withAlphaComponent(0.5).cgColor
            box.layer?.backgroundColor = look.effect.glow.withAlphaComponent(0.06).cgColor
            field.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(field)
            addArrangedSubview(box)
            NSLayoutConstraint.activate([
                box.widthAnchor.constraint(equalTo: widthAnchor),
                field.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
                field.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
                field.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
                field.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            ])
        }
        for (field, following) in zip(fields, fields.dropFirst() + fields.prefix(1)) { field.nextKeyView = following }
        if let problem {
            let label = NSTextField(labelWithString: problem)
            label.font = look.theme.footerFont
            label.textColor = a.error.nsColor
            insertArrangedSubview(label, at: 0)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func next(_ sender: NSSecureTextField) {
        if let i = fields.firstIndex(of: sender), i + 1 < fields.count { window?.makeFirstResponder(fields[i + 1]) } else { onReturn?() }
    }
}
