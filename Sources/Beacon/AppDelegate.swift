import AppKit
import BeaconCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let showOnLaunch: Bool
    private let snapshotPath: String?
    private var config = Config.standard
    private var configText: String?
    private let catalog = AppCatalog()
    private let icons = IconCache()
    private let running = RunningApps()
    private var panel: LauncherPanel!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var openItem: NSMenuItem?
    private var dictationItem: NSMenuItem?
    private var fillerWordsItem: NSMenuItem?
    private var allowPastingItem: NSMenuItem?
    private lazy var fillerWordsWindow = FillerWordsWindow()
    private var scripts: ScriptLauncher!
    private var dictation: Dictation!
    private var history: HistoryControl!
    private var pasteLastHotKey: HotKey?
    private var dictationHotKey: HotKey?
    /// The shortcut changed during a dictation; registering it again would lose the release of a held key.
    private var dictationHotKeyIsOutdated = false
    private var appHotKeys: [HotKey] = []
    private var configWatcher: FileWatcher?
    private var appWatcher: FileWatcher?

    init(showOnLaunch: Bool, snapshotPath: String?) {
        self.showOnLaunch = showOnLaunch
        self.snapshotPath = snapshotPath
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if snapshotPath == nil, quitIfAlreadyRunning() { return }
        if snapshotPath == nil { addNewSettings() }
        let error = loadConfig()

        panel = LauncherPanel(config: config, catalog: catalog, icons: icons, running: running)
        panel.onLaunch = { [weak self] entry in self?.launch(entry) }
        panel.onReveal = { app in NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
        panel.onOpenConfig = { [weak self] in self?.openConfig() }
        panel.onQuit = { [weak self] app in
            if let message = self?.running.quit(app) { self?.panel.showNotice(message) }
        }
        panel.onRestart = { [weak self] app in self?.restart(app) }
        running.onChange = { [weak self] in if self?.panel.isVisible == true { self?.panel.render() } }
        panel.showError(error, about: .config)
        scripts = ScriptLauncher(panel: panel, config: config)
        scripts.onStart = { [weak self] in self?.catalog.recordLaunch(.script($0)) }
        let hud = DictationHUD()
        history = HistoryControl(panel: panel, hud: hud, config: config)
        dictation = Dictation(panel: panel, hud: hud, history: history.history, config: config)
        panel.onDismiss = { [weak self] in self?.dictation.panelDismissed() }
        dictation.onEnd = { [weak self] in
            guard let self, self.dictationHotKeyIsOutdated else { return }
            self.registerDictationHotKey()
        }

        catalog.onChange = { [weak self] in
            guard let self else { return }
            self.icons.preload(self.catalog.apps)
            self.panel.reload(keepSelection: true)
            self.registerAppHotKeys()
        }
        catalog.scripts = config.scripts
        catalog.apply(config.search)

        applyStatusItem()
        registerHotKey()
        registerDictationHotKey()
        registerPasteLastHotKey()
        watchConfig()
        watchApps()
        applyLoginItem()

        if let snapshotPath {
            takeSnapshot(snapshotPath)
            return
        }
        dictation.prepareVocabulary()
        if showOnLaunch { panel.present() }
        warnIfSpotlightHoldsHotKey { [weak self] in self?.history.offerPassword() }
    }

    /// Waits for the app scan and icons, renders the panel to a PNG and quits.
    private func takeSnapshot(_ path: String) {
        panel.present()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated {
                self.panel.reload(keepSelection: false)
                do {
                    try self.panel.snapshot(to: URL(fileURLWithPath: path),
                                            query: ProcessInfo.processInfo.environment["BEACON_SNAPSHOT_QUERY"] ?? "")
                    print("wrote \(path)")
                    exit(0)
                } catch {
                    FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8))
                    exit(1)
                }
            }
        }
    }

    // MARK: Launching

    private func launch(_ entry: Entry) {
        switch entry {
        case .app(let app):
            catalog.recordLaunch(entry)
            open(app)
        case .command(let id, _):
            catalog.recordLaunch(entry)
            if let command = Command(id: id) { run(command) }
        case .script(let script): scripts.launch(script) // counted when it starts
        case .result(let text): TextInserter.copy(text)
        case .confirm, .line: break // only in lists of their own
        }
    }

    private func open(_ app: AppItem) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: cfg) { [weak self] _, error in
            guard let error else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    DialogPanel.alert("Couldn't open \(app.name)", error.localizedDescription, look: DialogLook(self.config, isError: true))
                }
            }
        }
    }

    private func restart(_ app: AppItem) {
        let message = running.restart(app) { [weak self] message in
            guard let self else { return }
            // The app may have taken the focus with a question, and closed Beacon.
            if self.panel.isVisible { return self.panel.showNotice(message) }
            DialogPanel.alert("Couldn't restart \(app.name)", message, look: DialogLook(self.config, isError: true))
        }
        if let message { panel.showNotice(message) }
    }

    private func run(_ command: Command) {
        switch command {
        case .fillerWords: editFillerWords()
        case .config: openConfig()
        case .pasteLast: history.pasteLast()
        case .unlockHistory: history.unlock()
        case .historyPassword: history.setPassword()
        case .clearHistory: history.clear()
        case .allowPasting: allowPasting()
        case .reload: reloadEverything()
        case .quit: NSApp.terminate(nil)
        }
    }

    /// Opening Beacon.app while it runs shows it, another way in without the menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.present()
        return false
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
        panel.showError(error, about: .config)
        guard error == nil else { return }
        // First, so that a shortcut can move from an app to Beacon itself.
        if config.appHotKeys != old.appHotKeys { unregisterAppHotKeys() }
        if config.hotkey != old.hotkey { registerHotKey() }
        if config.dictation.hotkey != old.dictation.hotkey { registerDictationHotKey() }
        if config.dictation.pasteLast != old.dictation.pasteLast { registerPasteLastHotKey() }
        if config.appHotKeys != old.appHotKeys { registerAppHotKeys() }
        if config.showMenuBarIcon != old.showMenuBarIcon { applyStatusItem() }
        if config.search != old.search {
            catalog.apply(config.search)
            watchApps()
        }
        if config.launchAtLogin != old.launchAtLogin { applyLoginItem() }
        if config != old {
            catalog.scripts = config.scripts
            scripts.config = config
            scripts.configChanged()
            panel.apply(config: config)
            dictation.config = config
            history.config = config
            if old.dictation.history == 0 { history.offerPassword() }
        }
        updateMenu()
    }

    private func watchConfig() {
        configWatcher = FileWatcher(paths: [ConfigLocation.directory.path], latency: 0.15, fileLevel: true) { [weak self] in
            MainActor.assumeIsolated { self?.reloadConfig() }
        }
    }

    private func watchApps() {
        appWatcher = FileWatcher(paths: config.search.paths, latency: 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.catalog.apply(self.config.search)
            }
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
        scripts.reload()
        registerHotKey()
        registerDictationHotKey()
        registerPasteLastHotKey()
        registerAppHotKeys()
        catalog.apply(config.search)
    }

    // MARK: Hotkey

    private func registerHotKey() {
        hotKey?.unregister()
        hotKey = HotKey(config.hotkey) { [weak self] in self?.panel.toggle() }
        panel.showError(hotKey == nil ? "couldn't register the hotkey \(config.hotkey): another app uses it" : nil, about: .hotKey)
        updateMenu()
    }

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
        panel.showError(failed.map { "couldn't register the dictation hotkey \($0): it is already in use" }, about: .dictationHotKey)
        updateMenu()
    }

    private func registerPasteLastHotKey() {
        pasteLastHotKey?.unregister()
        pasteLastHotKey = nil
        if let combo = config.dictation.pasteLast { pasteLastHotKey = HotKey(combo) { [weak self] in self?.history.pasteLast() } }
        let failed = pasteLastHotKey == nil ? config.dictation.pasteLast : nil
        panel.showError(failed.map { "couldn't register the paste_last shortcut \($0): it is already in use" }, about: .pasteLastHotKey)
    }

    /// Again whenever the apps change, since they come and go.
    private func registerAppHotKeys() {
        unregisterAppHotKeys()
        guard !catalog.apps.isEmpty else { return } // the first scan is still under way
        var problem: String?
        for wanted in config.appHotKeys {
            guard let app = wanted.find(in: catalog.apps) else {
                problem = problem ?? "hotkeys: there is no app \"\(wanted.app)\""
                continue
            }
            let key = HotKey(wanted.combo) { [weak self] in
                guard let self else { return }
                if self.panel.isVisible { self.panel.dismiss() }
                self.launch(.app(app))
            }
            if let key { appHotKeys.append(key) } else {
                problem = problem ?? "couldn't register the hotkey \(wanted.combo) for \(app.name): it is already in use"
            }
        }
        panel.showError(problem, about: .appHotKeys)
    }

    private func unregisterAppHotKeys() {
        for key in appHotKeys { key.unregister() }
        appHotKeys = []
    }

    /// `next` runs when there is no need to, or once it is answered.
    private func warnIfSpotlightHoldsHotKey(then next: @escaping () -> Void) {
        guard config.hotkey.keyCode == 49, config.hotkey.modifiers == [.command], HotKey.spotlightOwnsCmdSpace() else { return next() }
        DialogPanel.alert("Spotlight is using ⌘Space", """
        To open Beacon with ⌘Space, turn off "Show Spotlight search" in System Settings › Keyboard › \
        Keyboard Shortcuts… › Spotlight. Beacon picks it up right away. Until then, open Beacon from its menu bar icon, \
        or set another hotkey in the config.
        """, look: DialogLook(config), actions: [
            .init(title: "Open Keyboard Settings") {
                guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { return }
                NSWorkspace.shared.open(url)
            },
            .init(title: "Not Now", run: next),
        ])
    }

    // MARK: Menu bar

    private func applyStatusItem() {
        if config.showMenuBarIcon, statusItem == nil { setUpStatusItem() }
        if !config.showMenuBarIcon, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "light.beacon.max", accessibilityDescription: "Beacon")
            ?? NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Beacon")
        image?.isTemplate = true
        item.button?.image = image

        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Beacon", action: #selector(openPanel), keyEquivalent: "")
        menu.addItem(open)
        openItem = open
        let dictate = NSMenuItem(title: "Dictate", action: #selector(toggleDictation), keyEquivalent: "")
        menu.addItem(dictate)
        dictationItem = dictate
        let fillerWords = NSMenuItem(title: "Filler Words…", action: #selector(editFillerWords), keyEquivalent: "")
        menu.addItem(fillerWords)
        fillerWordsItem = fillerWords
        let allowPasting = NSMenuItem(title: "Allow Pasting…", action: #selector(allowPasting), keyEquivalent: "")
        menu.addItem(allowPasting)
        allowPastingItem = allowPasting
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Edit Config…", action: #selector(openConfig), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Reload", action: #selector(reloadEverything), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Beacon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for i in menu.items where i.action != #selector(NSApplication.terminate(_:)) { i.target = self }
        item.menu = menu
        statusItem = item
        updateMenu()
    }

    private func updateMenu() {
        openItem?.title = "Open Beacon    \(config.hotkey.glyphs.joined())"
        dictationItem?.isHidden = config.dictation.hotkey == nil
        fillerWordsItem?.isHidden = config.dictation.hotkey == nil
        dictationItem?.title = "Dictate    \(config.dictation.hotkey?.glyphs.joined() ?? "")"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        allowPastingItem?.isHidden = config.dictation.hotkey == nil || TextInserter.isAllowed
    }

    @objc private func toggleDictation() { dictation.toggle() }
    @objc private func editFillerWords() { fillerWordsWindow.show(look: DialogLook(config)) }
    @objc private func allowPasting() { TextInserter.requestPermission() }

    @objc private func openPanel() { panel.present() }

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
