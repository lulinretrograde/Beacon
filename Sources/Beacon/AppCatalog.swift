import Foundation
import BeaconCore

/// The apps Beacon knows about and how often each is opened.
@MainActor
final class AppCatalog {
    private(set) var apps: [AppItem] = []
    private var usage = UsageRanker.load(from: ConfigLocation.usageFile)
    var rankByUsage = true
    private var calculates = true
    /// Names of apps to leave out.
    private var exclude: Set<String> = []
    private var commands: [Entry] = []
    var scripts: [Script] = []
    private var settings: [Entry] = []
    private var listsSettings = false
    private var hasScannedSettings = false
    /// Runs after a rescan found a different set of apps.
    var onChange: (() -> Void)?
    /// Runs when System Settings has been read.
    var onSettings: (() -> Void)?

    init() { usage.prune() }

    func apply(_ search: Config.Search) {
        rankByUsage = search.rankByUsage
        calculates = search.calculator
        exclude = Set(search.exclude.map { $0.lowercased() })
        commands = search.commands ? Command.allCases.map(\.entry) : []
        listsSettings = search.settings
        scanSettings()
        rescan(roots: search.paths, maxDepth: search.maxDepth)
    }

    /// Once: the settings change only with macOS itself.
    private func scanSettings() {
        guard listsSettings, !hasScannedSettings else { return }
        hasScannedSettings = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = SettingsScanner.scan().map(Entry.setting)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.settings = found
                    self?.onSettings?()
                }
            }
        }
    }

    private func rescan(roots: [String], maxDepth: Int) {
        let exclude = exclude
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = AppScanner.scan(roots: roots, maxDepth: maxDepth).filter { !exclude.contains($0.name.lowercased()) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, found != self.apps else { return }
                    self.apps = found
                    self.onChange?()
                }
            }
        }
    }

    /// Everything, most used first, with nothing typed; otherwise fuzzy matches with usage as a tiebreaker,
    /// below the result if it is a calculation.
    func results(for query: String) -> [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let now = Date()
        let apps = apps.map(Entry.app)
        if q.isEmpty { return rankByUsage ? usage.ordered(apps, now: now, key: \.id) : apps }
        let usage = self.usage, byUsage = rankByUsage
        let entries = apps + commands + scripts.map(Entry.script) + (listsSettings ? settings : [])
        let result = calculates ? Calculator.result(of: q).map { [Entry.result($0)] } ?? [] : []
        return result + FuzzyMatcher.rank(entries, score: { $0.score(for: q) }, boost: { byUsage ? usage.boost($0.id, now: now) : 0 })
    }

    func recordLaunch(_ entry: Entry) {
        usage.recordLaunch(entry.id)
        try? usage.save(to: ConfigLocation.usageFile)
    }
}
