import AppKit
import BeaconCore

let args = CommandLine.arguments.dropFirst()

if args.contains("--help") {
    print("""
    usage: beacon [--check | --transcribe FILE]
      --check      validate the config and exit
      --transcribe print the speech in an audio file as text and exit
    config: \(ConfigLocation.file.path)
    """)
    exit(0)
}

if args.contains("--check") {
    do {
        let url = try ConfigLocation.ensureExists()
        let config = try Config.load(from: url)
        print("config ok: \(url.path)")
        print("dictation hotkey: \(config.dictation.hotkey?.description ?? "off")")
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
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
