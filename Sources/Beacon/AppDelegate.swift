import AppKit
import BeaconCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Problem { case config, hotKey }

    private var config = Config.standard
    private var configText: String?
    private var problems: [Problem: String] = [:]
    /// Tells about a new problem, since the menu is only seen when it is opened.
    private let notice = DictationHUD()
    private var statusItem: NSStatusItem!
    private var problemItems: [NSMenuItem] = []
    private var dictationItem: NSMenuItem?
    private var allowPastingItem: NSMenuItem?
    private lazy var fillerWordsWindow = FillerWordsWindow()
    private var dictation: Dictation!
    private var dictationHotKey: HotKey?
    /// The shortcut changed during a dictation; registering it again would lose the release of a held key.
    private var dictationHotKeyIsOutdated = false
    private var configWatcher: FileWatcher?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if quitIfAlreadyRunning() { return }
        addNewSettings()
        let error = loadConfig()

        dictation = Dictation(config: config)
        dictation.onEnd = { [weak self] in
            guard let self, self.dictationHotKeyIsOutdated else { return }
            self.registerDictationHotKey()
        }

        setUpStatusItem()
        report(error, about: .config)
        registerDictationHotKey()
        watchConfig()
        applyLoginItem()
        dictation.prepareVocabulary()
    }

    /// Only one Beacon at a time: a second copy started from the bundle leaves.
    private func quitIfAlreadyRunning() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0 != NSRunningApplication.current }
        guard !others.isEmpty else { return false }
        NSApp.terminate(nil)
        return true
    }

    // MARK: Config

    /// Writes settings that are new in this version into the config file, once, so that they can be
    /// found there. The file as it was stays next to it as config.toml.bak.
    private func addNewSettings() {
        let defaults = UserDefaults.standard, key = "offeredSettings"
        let known = Set(defaults.stringArray(forKey: key) ?? [])
        guard let url = try? ConfigLocation.ensureExists(), let text = try? String(contentsOf: url, encoding: .utf8),
              (try? Config.parse(text)) != nil else { return } // a broken file is tried again next time
        if let new = ConfigUpdate.addingMissing(to: text, known: known) {
            do {
                try text.write(to: url.appendingPathExtension("bak"), atomically: true, encoding: .utf8)
                // Through a link, so that a config kept in a dotfiles folder stays linked.
                try new.write(to: url.resolvingSymlinksInPath(), atomically: true, encoding: .utf8)
            } catch {
                NSLog("Beacon: adding new settings: \(error)")
                return
            }
        }
        defaults.set(ConfigUpdate.allSettings, forKey: key)
    }

    /// Loads the config file; on an error keeps the config in use and returns the message.
    @discardableResult
    private func loadConfig() -> String? {
        do {
            let url = try ConfigLocation.ensureExists()
            let text = try String(contentsOf: url, encoding: .utf8)
            configText = text
            config = try Config.parse(text)
            return nil
        } catch {
            return "config: \(error)"
        }
    }

    private func reloadConfig() {
        let text = try? String(contentsOf: ConfigLocation.file, encoding: .utf8)
        guard text != configText else { return }
        let old = config
        let error = loadConfig()
        report(error, about: .config)
        guard error == nil else { return }
        if config.dictation.hotkey != old.dictation.hotkey { registerDictationHotKey() }
        if config.launchAtLogin != old.launchAtLogin { applyLoginItem() }
        if config != old { dictation.config = config }
        updateMenu()
    }

    private func watchConfig() {
        configWatcher = FileWatcher(paths: [ConfigLocation.directory.path], latency: 0.15, fileLevel: true) { [weak self] in
            MainActor.assumeIsolated { self?.reloadConfig() }
        }
    }

    @objc private func openConfig() {
        guard let url = try? ConfigLocation.ensureExists() else { return }
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func reloadEverything() {
        configText = nil
        reloadConfig()
        registerDictationHotKey()
    }

    // MARK: Hotkey

    private func registerDictationHotKey() {
        dictationHotKeyIsOutdated = dictation.isActive
        guard !dictationHotKeyIsOutdated else { return }
        dictationHotKey?.unregister()
        dictationHotKey = nil
        if let combo = config.dictation.hotkey {
            dictationHotKey = HotKey(combo, release: { [weak self] in self?.dictation.released(at: HotKey.eventTime) },
                                     action: { [weak self] in self?.dictation.pressed(at: HotKey.eventTime) })
        }
        let failed = dictationHotKey == nil ? config.dictation.hotkey : nil
        report(failed.map { "couldn't register the dictation hotkey \($0): it is already in use" }, about: .hotKey)
        updateMenu()
    }

    // MARK: Problems

    private func report(_ message: String?, about problem: Problem) {
        let old = problems[problem]
        problems[problem] = message
        if let message, message != old { notice.show(message, isError: true, at: .screenBottom, config: config, hideAfter: 6) }
        updateMenu()
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image

        let menu = NSMenu()
        let dictate = NSMenuItem(title: "Dictate", action: #selector(toggleDictation), keyEquivalent: "")
        menu.addItem(dictate)
        dictationItem = dictate
        menu.addItem(NSMenuItem(title: "Insert Last Dictation", action: #selector(insertLastDictation), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Filler Words…", action: #selector(editFillerWords), keyEquivalent: ""))
        let allowPasting = NSMenuItem(title: "Allow Pasting…", action: #selector(allowPasting), keyEquivalent: "")
        menu.addItem(allowPasting)
        allowPastingItem = allowPasting
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Edit Config…", action: #selector(openConfig), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Reload", action: #selector(reloadEverything), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Beacon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for i in menu.items where i.action != #selector(NSApplication.terminate(_:)) { i.target = self }
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateMenu()
    }

    private func updateMenu() {
        guard let menu = statusItem?.menu else { return }
        dictationItem?.title = "Dictate    \(config.dictation.hotkey?.glyphs.joined() ?? "")"
        for item in problemItems { menu.removeItem(item) }
        problemItems = problems.values.sorted().map { message in
            let item = NSMenuItem(title: message, action: nil, keyEquivalent: "")
            item.attributedTitle = NSAttributedString(string: message, attributes: [.foregroundColor: config.appearance.error.nsColor])
            item.isEnabled = false
            return item
        }
        if !problemItems.isEmpty { problemItems.append(.separator()) }
        for (i, item) in problemItems.enumerated() { menu.insertItem(item, at: i) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        allowPastingItem?.isHidden = TextInserter.isAllowed
    }

    @objc private func toggleDictation() { dictation.toggle() }
    @objc private func insertLastDictation() { dictation.insertLast() }
    @objc private func editFillerWords() { fillerWordsWindow.show(look: DialogLook(config)) }
    @objc private func allowPasting() { TextInserter.requestPermission() }

    // MARK: Login item

    private func applyLoginItem() {
        // Only an installed app bundle can be a login item; `swift run` builds are skipped.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let service = SMAppService.mainApp
        do {
            if config.launchAtLogin, service.status != .enabled { try service.register() }
            if !config.launchAtLogin, service.status == .enabled { try service.unregister() }
        } catch {
            NSLog("Beacon: login item: \(error)")
        }
    }
}
