import Foundation
import BeaconCore

/// The apps Beacon knows about and how often each is opened.
@MainActor
final class AppCatalog {
    private(set) var apps: [AppItem] = []
    private var usage = UsageRanker.load(from: ConfigLocation.usageFile)
    var rankByUsage = true
    /// Runs after a rescan found a different set of apps.
    var onChange: (() -> Void)?

    init() { usage.prune() }

    func rescan(roots: [String], maxDepth: Int) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = AppScanner.scan(roots: roots, maxDepth: maxDepth)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, found != self.apps else { return }
                    self.apps = found
                    self.onChange?()
                }
            }
        }
    }

    /// Everything, most used first, with nothing typed; otherwise fuzzy matches with usage as a tiebreaker.
    func results(for query: String) -> [AppItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let now = Date()
        if q.isEmpty { return rankByUsage ? usage.ordered(apps, now: now, key: \.path) : apps }
        let usage = self.usage, byUsage = rankByUsage
        return FuzzyMatcher.rank(q, apps, name: \.name, boost: { byUsage ? usage.boost($0.path, now: now) : 0 })
    }

    func recordLaunch(_ app: AppItem) {
        usage.recordLaunch(app.path)
        try? usage.save(to: ConfigLocation.usageFile)
    }
}
