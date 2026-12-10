import AppKit
import BeaconCore

let args = CommandLine.arguments.dropFirst()

// AutoFill would put a blank window of its own under the search field; Beacon has nothing to fill.
UserDefaults.standard.register(defaults: ["NSAutoFillHeuristicsEnabled": false])

if args.contains("--help") {
    print("""
    usage: beacon [--check | --show | --snapshot FILE | --transcribe FILE]
      --check      validate the config, count the apps found, and exit
      --show       open the launcher right away
      --snapshot   render the launcher to a PNG and exit
      --transcribe print the speech in an audio file as text and exit
    config: \(ConfigLocation.file.path)
    """)
    exit(0)
}

if args.contains("--check") {
    do {
        let url = try ConfigLocation.ensureExists()
        let config = try Config.load(from: url)
        let apps = AppScanner.scan(roots: config.search.paths, maxDepth: config.search.maxDepth)
        print("config ok: \(url.path)")
        print("hotkey: \(config.hotkey)")
        print("apps found: \(apps.count)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("config error: \(error)\n".utf8))
        exit(1)
    }
}

if let i = args.firstIndex(of: "--transcribe") {
    guard args.index(after: i) < args.endIndex else {
        FileHandle.standardError.write(Data("--transcribe needs an audio file\n".utf8))
        exit(1)
    }
    let file = URL(fileURLWithPath: args[args.index(after: i)])
    Task.detached {
        do {
            if !Transcriber.isDownloaded {
                FileHandle.standardError.write(Data("downloading the speech model…\n".utf8))
                try await Transcriber.download { _ in }
            }
            print(try await Transcriber().transcribe(file))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("transcription failed: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let snapshot = args.firstIndex(of: "--snapshot").flatMap { args.index(after: $0) < args.endIndex ? args[args.index(after: $0)] : nil }
    let delegate = AppDelegate(showOnLaunch: args.contains("--show"), snapshotPath: snapshot)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
