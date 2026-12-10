import AppKit
import BeaconCore

final class FlippedView: NSView {
    var onScroll: ((NSEvent) -> Void)?
    override var isFlipped: Bool { true }
    override func scrollWheel(with event: NSEvent) { onScroll?(event) }
}

/// The floating search window: a search field, a window of result rows, and a footer.
/// It is a non-activating panel, so the app you were in stays active underneath and gets
/// its focus back as soon as Beacon hides.
@MainActor
final class LauncherPanel: NSPanel, NSWindowDelegate, NSTextFieldDelegate {
    var onLaunch: ((Entry) -> Void)?
    var onReveal: ((AppItem) -> Void)?
    var onQuit: ((AppItem) -> Void)?
    var onRestart: ((AppItem) -> Void)?
    var onOpenConfig: (() -> Void)?
    var onDismiss: (() -> Void)?

    private let catalog: AppCatalog
    private let icons: IconCache
    private let running: RunningApps
    private lazy var rootMode = RootMode(placeholder: config.appearance.placeholder, catalog: catalog) { [weak self] in self?.onLaunch?($0) }
    /// The list on top of the root; nil while the root shows.
    private var subMode: PanelMode?
    private var mode: PanelMode { subMode ?? rootMode }
    /// What was typed in the root, to find it again on the way back.
    private var rootQuery = ""
    private var config: Config
    private var theme: Theme

    private let root = FlippedView()
    private var glass: NSVisualEffectView?
    private let field = NSTextField()
    private let divider = CALayer()
    private let footer = FooterView()
    private var rows: [ResultRow] = []
    private var kindWidth: CGFloat = 0

    private var results: [Entry] = []
    private var selected = 0
    private var offset = 0
    private var scrollRemainder: CGFloat = 0
    private var keyMonitor: Any?
    private var problems: [Problem: String] = [:]
    /// Something to know about the last key, gone with the next one.
    private var notice: String?

    /// What can be wrong at the same time; the footer shows the first.
    enum Problem: CaseIterable { case config, hotKey, dictationHotKey, appHotKeys }

    /// The search field's editor with macOS typing aids off; each of them would pop a window of its
    /// own over a borderless panel.
    private let editor: NSTextView = {
        let e = NSTextView()
        e.isFieldEditor = true
        e.isAutomaticTextCompletionEnabled = false
        e.isAutomaticSpellingCorrectionEnabled = false
        e.isContinuousSpellCheckingEnabled = false
        e.isAutomaticTextReplacementEnabled = false
        e.isAutomaticQuoteSubstitutionEnabled = false
        e.isAutomaticDashSubstitutionEnabled = false
        e.isGrammarCheckingEnabled = false
        e.enabledTextCheckingTypes = 0
        if #available(macOS 14.0, *) { e.inlinePredictionType = .no }
        if #available(macOS 15.0, *) { e.writingToolsBehavior = .none }
        return e
    }()

    init(config: Config, catalog: AppCatalog, icons: IconCache, running: RunningApps) {
        self.config = config
        self.catalog = catalog
        self.icons = icons
        self.running = running
        theme = Theme(config.appearance)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 750, height: 474),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        delegate = self

        root.wantsLayer = true
        root.onScroll = { [weak self] in self?.scrolled($0) }
        contentView = root

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isBezeled = false
        // Not usesSingleLineMode: it draws the placeholder several points above the caret and typed text.
        // Pasted line breaks are removed in controlTextDidChange instead.
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        root.addSubview(field)
        root.layer?.addSublayer(divider)
        root.addSubview(footer)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self else { return event }
            return self.handleKey(event) ? nil : event
        }
        apply(config: config)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if let f = object as? NSTextField, f === field { return editor }
        return super.fieldEditor(createFlag, for: object)
    }

    // MARK: Configuration

    func apply(config: Config) {
        self.config = config
        theme = Theme(config.appearance)
        rootMode.placeholder = config.appearance.placeholder
        let a = config.appearance
        let w = CGFloat(a.width), h = CGFloat(a.height), pad = CGFloat(a.padding)
        setContentSize(NSSize(width: w, height: h))

        let layer = root.layer!
        layer.cornerRadius = CGFloat(a.cornerRadius)
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.borderWidth = CGFloat(a.borderWidth)
        layer.borderColor = a.border.cgColor
        if a.glass {
            if glass == nil {
                let g = NSVisualEffectView()
                g.material = .hudWindow
                g.blendingMode = .behindWindow
                g.state = .active
                root.addSubview(g, positioned: .below, relativeTo: nil)
                glass = g
            }
            glass?.frame = NSRect(x: 0, y: 0, width: w, height: h)
            layer.backgroundColor = a.background.nsColor.withAlphaComponent(a.background.a * 0.55).cgColor
        } else {
            glass?.removeFromSuperview()
            glass = nil
            layer.backgroundColor = a.background.cgColor
        }

        // Search field, with its text lined up with the names in the rows.
        let textX = a.showIcons ? pad * 2 + theme.iconSize + pad * 1.25 : pad * 2
        field.font = theme.searchFont
        field.textColor = a.foreground.nsColor
        field.frame = NSRect(x: textX - 2, y: floor((theme.searchBarHeight - theme.searchLineHeight) / 2),
                             width: w - textX - pad * 2, height: theme.searchLineHeight)
        editor.insertionPointColor = a.foreground.nsColor
        editor.selectedTextAttributes = [.backgroundColor: a.selection.nsColor, .foregroundColor: a.foreground.nsColor]

        // Rows.
        kindWidth = (Entry.kinds.map { theme.width(of: $0, theme.font) }.max() ?? 0) + 4
        while rows.count < theme.visibleRows {
            let row = ResultRow()
            let index = rows.count
            row.onClick = { [weak self] in self?.clicked(index) }
            root.addSubview(row)
            rows.append(row)
        }
        while rows.count > theme.visibleRows { rows.removeLast().removeFromSuperview() }
        for (i, row) in rows.enumerated() {
            row.frame = NSRect(x: pad, y: theme.searchBarHeight + CGFloat(i) * CGFloat(a.rowHeight),
                               width: w - pad * 2, height: CGFloat(a.rowHeight))
            row.apply(theme, kindWidth: kindWidth)
        }

        // Footer.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        divider.isHidden = !a.footer
        divider.backgroundColor = a.border.cgColor
        divider.frame = NSRect(x: 0, y: h - theme.footerHeight, width: w, height: 1)
        CATransaction.commit()
        footer.isHidden = !a.footer
        footer.frame = NSRect(x: 0, y: h - theme.footerHeight, width: w, height: theme.footerHeight)
        footer.theme = theme
        showMode()

        icons.setPixelSize(Int(theme.iconSize * (screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)))
        icons.preload(catalog.apps)
        if isVisible { position() }
        reload(keepSelection: true)
        invalidateShadow()
    }

    /// The texts that depend on the mode.
    private func showMode() {
        field.placeholderAttributedString = NSAttributedString(string: mode.placeholder, attributes: [
            .font: theme.searchFont, .foregroundColor: config.appearance.dimmed.nsColor,
        ])
        let k = config.keybinds
        footer.hints = [
            subMode == nil ? nil : FooterView.Hint(label: "Back", keys: k.close.first?.glyphs ?? []),
            mode.canReveal ? .init(label: "Show in Finder", keys: k.reveal.first?.glyphs ?? []) : nil,
            .init(label: mode.launchLabel, keys: k.launch.first?.glyphs ?? []),
        ].compactMap { $0 }.filter { !$0.keys.isEmpty }
    }

    /// nil when it is solved.
    func showError(_ message: String?, about problem: Problem) {
        problems[problem] = message
        updateFooterMessage()
    }

    func showNotice(_ message: String) {
        notice = message
        updateFooterMessage()
    }

    // MARK: Showing and hiding

    func toggle() {
        if isVisible && isKeyWindow { dismiss() } else { present() }
    }

    func present() {
        if !isVisible {
            running.refresh()
            field.stringValue = ""
            reload(keepSelection: false)
            position()
        }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
    }

    func dismiss() {
        orderOut(nil)
        if subMode != nil { makeFirstResponder(nil) } // as in show(_:query:)
        subMode = nil
        rootQuery = ""
        showMode()
        field.stringValue = ""
        onDismiss?()
    }

    // MARK: Modes

    /// Shows a list of its own, in place of the root or of another such list.
    func push(_ new: PanelMode) {
        if subMode == nil { rootQuery = field.stringValue }
        show(new, query: "")
    }

    /// Back to the root, with the text that was typed there.
    func pop() {
        guard subMode != nil else { return }
        show(nil, query: rootQuery)
    }

    func isShowing(_ other: PanelMode) -> Bool { mode === other }

    private func show(_ new: PanelMode?, query: String) {
        subMode = new
        // While it is edited, the field keeps drawing the placeholder it had when that began.
        makeFirstResponder(nil)
        showMode()
        field.stringValue = query
        makeFirstResponder(field)
        editor.selectedRange = NSRange(location: (query as NSString).length, length: 0)
        reload(keepSelection: false)
    }

    /// Types `text` at the caret of the search field, as if it came from the keyboard.
    func insert(_ text: String) {
        makeFirstResponder(field)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        let underMouse = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
        guard let screen = (config.openOn == .mouse ? underMouse : nil) ?? NSScreen.main
        else { return }
        let a = config.appearance
        let f = screen.frame
        setFrameOrigin(NSPoint(x: round(f.midX - CGFloat(a.width) / 2),
                               y: round(f.maxY - CGFloat(a.topOffset) - CGFloat(a.height))))
    }

    /// Renders the panel as it looks now to a PNG, for checking the design without screen recording.
    func snapshot(to url: URL, query: String = "") throws {
        if !query.isEmpty {
            field.stringValue = query
            reload(keepSelection: false)
        }
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        let scale = backingScaleFactor
        let size = root.bounds.size
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let layer = root.layer else { throw CocoaError(.fileWriteUnknown) }
        ctx.scaleBy(x: scale, y: scale)
        // The view is flipped; render(in:) draws in the layer's own (unflipped) space.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        layer.render(in: ctx)
        guard let image = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
    }

    func windowDidResignKey(_ notification: Notification) {
        if config.closeOnFocusLoss { dismiss() }
    }

    func windowDidChangeBackingProperties(_ notification: Notification) { apply(config: config) }

    // MARK: Results

    /// Re-runs the search, e.g. after the app list changed.
    func reload(keepSelection: Bool) {
        let previous = results.indices.contains(selected) ? results[selected] : nil
        results = mode.results(for: field.stringValue)
        selected = 0
        offset = 0
        if !keepSelection { notice = nil }
        if keepSelection, let previous, let i = results.firstIndex(of: previous) { select(i) }
        render()
        updateFooterMessage()
    }

    func controlTextDidChange(_ obj: Notification) {
        let text = field.stringValue
        if text.contains(where: \.isNewline) {
            field.stringValue = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        }
        reload(keepSelection: false)
    }

    /// Draws the rows again, e.g. after an app has quit.
    func render() {
        for (i, row) in rows.enumerated() {
            let index = offset + i
            guard index < results.count else { row.clear(); continue }
            let entry = results[index]
            row.show(RowModel(title: entry.name, detail: entry.detail, kind: entry.kind, highlighted: entry.app.map { running.contains($0) } ?? false,
                              icon: config.appearance.showIcons ? icons.icon(for: entry) : nil),
                     selected: index == selected)
        }
    }

    private func updateFooterMessage() {
        if let notice {
            footer.message = notice
            footer.messageIsError = false
        } else if subMode == nil, let problem = Problem.allCases.lazy.compactMap({ self.problems[$0] }).first {
            footer.message = problem
            footer.messageIsError = true
        } else {
            footer.message = mode.footer(query: field.stringValue, found: results.count)
            footer.messageIsError = false
        }
    }

    private func select(_ index: Int) {
        guard !results.isEmpty else { selected = 0; offset = 0; return }
        selected = min(max(0, index), results.count - 1)
        let visible = rows.count
        if selected < offset { offset = selected }
        if selected >= offset + visible { offset = selected - visible + 1 }
    }

    private func move(_ delta: Int, wrap: Bool) {
        guard !results.isEmpty else { return }
        var target = selected + delta
        if wrap { target = (target % results.count + results.count) % results.count }
        select(target)
        render()
        notice = nil
        updateFooterMessage()
    }

    private func scrolled(_ event: NSEvent) {
        guard results.count > rows.count else { return }
        let rowH = CGFloat(config.appearance.rowHeight)
        scrollRemainder += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * rowH
        let steps = Int(scrollRemainder / rowH)
        guard steps != 0 else { return }
        scrollRemainder -= CGFloat(steps) * rowH
        offset = min(max(0, offset - steps), results.count - rows.count)
        // Keep the selection on screen.
        selected = min(max(selected, offset), offset + rows.count - 1)
        render()
    }

    private func clicked(_ rowIndex: Int) {
        let index = offset + rowIndex
        guard index < results.count else { return }
        select(index)
        render()
        launchSelected()
    }

    private var selectedApp: AppItem? { results.indices.contains(selected) ? results[selected].app : nil }

    private func launchSelected() {
        guard results.indices.contains(selected) else { return }
        // Closing goes back to the root and empties the field.
        let mode = mode, entry = results[selected], query = field.stringValue
        if mode.closes(for: entry) { dismiss() }
        mode.run(entry, query: query)
    }

    // MARK: Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        var mods: KeyCombo.Modifiers = []
        if flags.contains(.command) { mods.insert(.command) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.shift) { mods.insert(.shift) }
        let pressed = KeyCombo(keyCode: event.keyCode, modifiers: mods)
        let k = config.keybinds
        func hit(_ list: [KeyCombo]) -> Bool { list.contains { $0.keyCode == pressed.keyCode && $0.modifiers == mods } }

        if hit(k.close) {
            if subMode == nil { dismiss() } else { pop() }
            return true
        }
        if hit(k.next) { move(1, wrap: true); return true }
        if hit(k.previous) { move(-1, wrap: true); return true }
        if hit(k.launch) { launchSelected(); return true }
        if hit(k.reveal) {
            if let app = selectedApp { dismiss(); onReveal?(app) }
            return true
        }
        if hit(k.quit) { if let app = selectedApp { onQuit?(app) }; return true }
        if hit(k.restart) { if let app = selectedApp { onRestart?(app) }; return true }
        if hit(k.pageDown) { move(rows.count, wrap: false); return true }
        if hit(k.pageUp) { move(-rows.count, wrap: false); return true }
        if hit(k.config) { dismiss(); onOpenConfig?(); return true }
        return false
    }
}
