import BeaconCore

/// What the launcher panel shows: the root with the apps, or a list of its own on top of it.
@MainActor
protocol PanelMode: AnyObject {
    /// Shown in the empty search field.
    var placeholder: String { get }
    /// What return does, for the footer.
    var launchLabel: String { get }
    /// Whether ⌘↩ has something to show in Finder here.
    var canReveal: Bool { get }
    func results(for query: String) -> [Entry]
    func footer(query: String, found: Int) -> String
    /// Whether the panel goes away before `run`.
    func closes(for entry: Entry) -> Bool
    func run(_ entry: Entry, query: String)
}

/// The list Beacon opens with: every app, and whatever matches the typed text.
@MainActor
final class RootMode: PanelMode {
    var placeholder: String
    private let catalog: AppCatalog
    private let launch: (Entry) -> Void

    init(placeholder: String, catalog: AppCatalog, launch: @escaping (Entry) -> Void) {
        self.placeholder = placeholder
        self.catalog = catalog
        self.launch = launch
    }

    let launchLabel = "Open"
    let canReveal = true
    func results(for query: String) -> [Entry] { catalog.results(for: query) }
    func footer(query: String, found: Int) -> String { query.isEmpty ? "\(catalog.apps.count) apps" : "\(found) found" }
    func closes(for entry: Entry) -> Bool {
        if case .script(let script) = entry { return !script.needsPanel }
        return true
    }
    func run(_ entry: Entry, query: String) { launch(entry) }
}
