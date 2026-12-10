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
    /// Runs after a rescan found a different set of apps.
    var onChange: (() -> Void)?

    init() { usage.prune() }

    func apply(_ search: Config.Search) {
        rankByUsage = search.rankByUsage
        calculates = search.calculator
        exclude = Set(search.exclude.map { $0.lowercased() })
        commands = search.commands ? Command.allCases.map(\.entry) : []
        rescan(roots: search.paths, maxDepth: search.maxDepth)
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
        let result = calculates ? Calculator.result(of: q).map { [Entry.result($0)] } ?? [] : []
        return result + FuzzyMatcher.rank(q, apps + commands + scripts.map(Entry.script), name: \.name, boost: { byUsage ? usage.boost($0.id, now: now) : 0 })
    }

    func recordLaunch(_ entry: Entry) {
        usage.recordLaunch(entry.id)
        try? usage.save(to: ConfigLocation.usageFile)
    }
}
