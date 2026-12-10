import AppKit
import BeaconCore

/// Which of the listed apps are running, and quitting or restarting them.
@MainActor
final class RunningApps {
    /// Runs after an app was started or has quit.
    var onChange: (() -> Void)?
    private var paths: Set<String> = []
    /// Apps in /Applications can be links, e.g. Safari; a running app knows only its real place.
    private var resolved: [String: String] = [:]
    private var restarting: Set<String> = []

    init() {
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                    self?.onChange?()
                }
            }
        }
    }

    func refresh() {
        resolved.removeAll()
        paths = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap { $0.bundleURL?.resolvingSymlinksInPath().path })
    }

    func contains(_ app: AppItem) -> Bool { paths.contains(path(of: app)) }

    private func path(of app: AppItem) -> String {
        if let known = resolved[app.path] { return known }
        let path = URL(fileURLWithPath: app.path).resolvingSymlinksInPath().path
        resolved[app.path] = path
        return path
    }

    private func instances(of app: AppItem) -> [NSRunningApplication] {
        let path = path(of: app)
        return NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == path }
    }

    private func isBeacon(_ app: AppItem) -> Bool { path(of: app) == Bundle.main.bundleURL.resolvingSymlinksInPath().path }

    /// Asks `app` to quit; it may ask about unsaved changes first. Returns a message when there is something to say.
    func quit(_ app: AppItem) -> String? {
        if isBeacon(app) { return nil }
        let running = instances(of: app)
        if running.isEmpty { return "\(app.name) isn't running" }
        // It would stay away, and the desktop's icons with it.
        if running.contains(where: { $0.bundleIdentifier == "com.apple.finder" }) { return "Finder can only be restarted" }
        return running.map { $0.terminate() }.contains(false) ? "\(app.name) can't be quit" : nil
    }

    /// Quits `app` and opens it again in the background. `failed` gets a message if it didn't work, seconds later.
    func restart(_ app: AppItem, failed: @escaping (String) -> Void) -> String? {
        if isBeacon(app) { return nil }
        let running = instances(of: app), path = path(of: app)
        if running.isEmpty { return "\(app.name) isn't running" }
        guard restarting.insert(path).inserted else { return nil }
        guard !running.map({ $0.terminate() }).contains(false) else {
            restarting.remove(path)
            return "\(app.name) can't be quit"
        }
        Task {
            defer { restarting.remove(path) }
            let giveUp = ContinuousClock.now + .seconds(10)
            while running.contains(where: { !$0.isTerminated }) {
                guard ContinuousClock.now < giveUp else {
                    return failed("\(app.name) is still open. It may be asking something.")
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            // macOS needs a moment before it opens an app that has just quit.
            try? await Task.sleep(for: .milliseconds(300))
            let options = NSWorkspace.OpenConfiguration()
            options.activates = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: options)
            } catch {
                failed("\(app.name) has quit, but couldn't be opened again: \(error.localizedDescription)")
            }
        }
        return nil
    }
}
