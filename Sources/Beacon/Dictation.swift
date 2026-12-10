import AppKit
import AVFoundation
import BeaconCore

/// Hotkey, talk, hotkey: the words land in Beacon's search field when it is open, or else in the app in front.
@MainActor
final class Dictation {
    private enum State { case idle, preparing, listening, transcribing }

    var config: Config
    private let panel: LauncherPanel
    private let transcriber = Transcriber()
    private let hud = DictationHUD()
    private let aura = CursorAura()
    private var state = State.idle
    private var recorder: Recorder?
    private var work: Task<Void, Never>?
    private var escape: HotKey?
    private var startedInPanel = false

    init(panel: LauncherPanel, config: Config) {
        self.panel = panel
        self.config = config
    }

    func toggle() {
        switch state {
        case .idle: prepare()
        case .listening: finish()
        case .preparing, .transcribing: break
        }
    }

    /// Closing Beacon drops a dictation meant for its search field.
    func panelDismissed() {
        if startedInPanel, state == .listening || state == .transcribing { cancel() }
    }

    private func prepare() {
        state = .preparing
        startedInPanel = panel.isKeyWindow
        work = Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    return fail("Allow Beacon to use the microphone in System Settings › Privacy & Security")
                }
                if Transcriber.isDownloaded {
                    try listen()
                } else {
                    try await download()
                }
            } catch {
                fail(error.localizedDescription)
            }
        }
    }

    /// The download takes minutes, so it ends with a message and not with a live microphone.
    private func download() async throws {
        // At the bottom of the screen: for minutes, it would be in the way next to the pointer.
        show("Downloading the speech model…", at: .screenBottom)
        try await Transcriber.download { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.state == .preparing else { return }
                self.show("Downloading the speech model… \(Int(fraction * 100))%", at: .screenBottom)
            }
        }
        show("Preparing the speech model…", at: .screenBottom)
        try await transcriber.load()
        state = .idle
        let key = config.dictation.hotkey.map { $0.glyphs.joined() + " to start" } ?? "ready"
        show("Dictation is ready: \(key)", at: .screenBottom, hideAfter: 5)
    }

    private func listen() throws {
        // The microphone permission dialog takes focus, which closes Beacon.
        if startedInPanel, !panel.isVisible { state = .idle; return }
        let recorder = Recorder { [weak self] level in
            Task { @MainActor in
                guard let self, self.state == .listening else { return }
                self.aura.setLevel(CGFloat(level))
            }
        }
        try recorder.start()
        self.recorder = recorder
        state = .listening
        escape = (try? KeyCombo(parsing: "escape")).flatMap { HotKey($0) { [weak self] in self?.cancel() } }
        hud.hide()
        aura.show(.listening)
        // Ready by the time the talking is done; a failure shows up when transcribing.
        Task { [transcriber] in _ = try? await transcriber.load() }
    }

    private func finish() {
        guard let recorder else { return }
        state = .transcribing
        aura.show(.transcribing)
        work = Task {
            // The end of the last word may still be on its way from the microphone.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let samples = recorder.stop()
            self.recorder = nil
            do {
                // The model needs a moment of audio; anything shorter is an accidental press.
                let text = samples.count < Int(Recorder.sampleRate * 0.3) ? "" : FillerWords.load().remove(from: try await transcriber.transcribe(samples))
                guard !Task.isCancelled else { return }
                end()
                deliver(text)
            } catch {
                guard !Task.isCancelled else { return }
                fail(error.localizedDescription)
            }
        }
    }

    private func deliver(_ text: String) {
        guard !text.isEmpty else { return show("Didn't hear anything", hideAfter: 2) }
        if startedInPanel || panel.isKeyWindow {
            panel.insert(DictatedText.searchQuery(from: text))
        } else if !TextInserter.insert(text) {
            show("Copied, press ⌘V. To have it pasted for you: menu bar icon › Allow Pasting…", hideAfter: 6)
        }
    }

    private func cancel() {
        work?.cancel()
        end()
    }

    private func fail(_ message: String) {
        end()
        show("Dictation: \(message)", isError: true, hideAfter: 6)
    }

    private func end() {
        recorder?.stop()
        recorder = nil
        escape?.unregister()
        escape = nil
        state = .idle
        hud.hide()
        aura.hide()
    }

    private func show(_ text: String, isError: Bool = false, at place: DictationHUD.Place = .pointer, hideAfter: TimeInterval? = nil) {
        hud.show(text, isError: isError, at: place, appearance: config.appearance, hideAfter: hideAfter)
    }
}
