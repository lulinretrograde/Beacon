import AppKit
import AVFoundation
import BeaconCore
import Carbon.HIToolbox

/// Hotkey, talk, hotkey, or talk while holding it: the words land in Beacon's search field when it is open, or else in the app in front.
@MainActor
final class Dictation {
    private enum State { case idle, preparing, listening, transcribing }

    var config: Config {
        didSet {
            aura.apply(config.effect)
            if config.dictation.vocabulary != oldValue.dictation.vocabulary { prepareVocabulary() }
        }
    }
    private let panel: LauncherPanel
    private let transcriber = Transcriber()
    private let hud = DictationHUD()
    /// What was dictated last, only in memory.
    private var last: String?
    private let aura: CursorAura
    private var state = State.idle
    private var key = HoldToTalk()
    private var isDownloadingVocabulary = false
    var isActive: Bool { state != .idle }
    /// Runs whenever a dictation is over, however it ended.
    var onEnd: (() -> Void)?
    private var recorder: Recorder?
    /// The name already reported as missing; once is enough.
    private var missingMicrophone: String?
    private var work: Task<Void, Never>?
    private var escape: HotKey?
    private var startedInPanel = false
    /// Reads along while you talk, when live typing is on and possible.
    private var reading: Task<Void, Never>?
    private var session = LiveSession()
    private var typer: LiveTyper?

    init(panel: LauncherPanel, config: Config) {
        self.panel = panel
        self.config = config
        aura = CursorAura(config.effect)
    }

    func toggle() { run(key.pressed()) }

    func pressed(at time: Double) { run(key.pressed(at: time)) }

    func released(at time: Double) { run(key.released(at: time, hold: config.dictation.hold)) }

    private func run(_ action: HoldToTalk.Action?) {
        switch action {
        case .start: prepare()
        case .stop: finish()
        case nil: break
        }
    }

    /// Closing Beacon drops a dictation meant for its search field.
    func panelDismissed() {
        // With a recorder, because the permission dialog closes Beacon too.
        if startedInPanel, state == .listening || state == .transcribing || recorder != nil { cancel() }
    }

    /// Downloads the small model for the vocabulary when there is one. Dictation works meanwhile, and
    /// without it: then only the spelling is corrected.
    func prepareVocabulary() {
        guard config.dictation.hotkey != nil, !config.dictation.vocabulary.words.isEmpty, Transcriber.isDownloaded,
              !VocabularyBooster.isDownloaded, !isDownloadingVocabulary else { return }
        isDownloadingVocabulary = true
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.isDownloadingVocabulary, self.state == .idle else { return }
                self.show("Downloading the model for your vocabulary… \(Int(fraction * 100))%", at: .screenBottom)
            }
        }
        Task {
            do {
                try await VocabularyBooster.download(progress: progress)
                isDownloadingVocabulary = false
                if state == .idle { show("Your vocabulary is ready", at: .screenBottom, hideAfter: 3) }
                loadVocabulary()
            } catch {
                isDownloadingVocabulary = false
                NSLog("Beacon: vocabulary model: \(error)")
                if state == .idle { show("Couldn't download the model for your vocabulary; names are only spelled your way", at: .screenBottom, hideAfter: 5) }
            }
        }
    }

    /// Done when a dictation starts, so that the model takes no memory before. Quick when nothing changed.
    private func loadVocabulary() {
        let words = config.dictation.vocabulary.words
        Task { [transcriber] in
            do { try await transcriber.booster.use(words) } catch { NSLog("Beacon: vocabulary model: \(error)") }
        }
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
                    try await listen()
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
        becomeIdle()
        let key = config.dictation.hotkey.map { $0.glyphs.joined() + " to start" } ?? "ready"
        show("Dictation is ready: \(key)", at: .screenBottom, hideAfter: 5)
        prepareVocabulary()
    }

    private func listen() async throws {
        // The microphone permission dialog takes focus, which closes Beacon.
        if startedInPanel, !panel.isVisible { return becomeIdle() }
        let choice = config.dictation.microphone
        let recorder = Recorder(choice) { [weak self] level in
            Task { @MainActor in
                guard let self, self.state == .listening else { return }
                self.aura.setLevel(CGFloat(level))
            }
        }
        self.recorder = recorder
        aura.show(.starting)
        escape = (try? KeyCombo(parsing: "escape")).flatMap { HotKey($0) { [weak self] in self?.cancel() } }
        let found: Bool
        do { found = try await recorder.start() } catch {
            guard self.recorder === recorder else { return }
            throw error
        }
        // Starting takes a moment, in which the dictation may have been cancelled.
        guard self.recorder === recorder else { return }
        state = .listening
        hud.hide()
        if !found, case .named(let name) = choice, missingMicrophone != name {
            missingMicrophone = name
            show("No microphone called \"\(name)\" found, using another one", hideAfter: 4)
        }
        aura.show(.listening)
        loadVocabulary()
        session = LiveSession()
        typer = nil
        if config.dictation.live, startedInPanel || TextInserter.isAllowed {
            if !startedInPanel { typer = LiveTyper() }
            reading = Task { await readAlong(recorder) }
        } else {
            // Ready by the time the talking is done; a failure shows up when transcribing.
            Task { [transcriber] in _ = try? await transcriber.load() }
        }
        run(key.ready())
    }

    private var fillers: FillerWords { config.dictation.removeFillers ? .load() : FillerWords([]) }

    private func clean(_ text: String) -> String {
        let vocabulary = config.dictation.vocabulary
        let text = vocabulary.apply(to: fillers.remove(from: text))
        return config.dictation.digits ? NumberWords.digits(in: text, except: vocabulary) : text
    }

    private func readAlong(_ recorder: Recorder) async {
        let fillers = fillers
        while !Task.isCancelled {
            do {
                var next = session
                let text = try await next.step(recorder.recorded(from: next.offset), transcriber: transcriber, fillers: fillers,
                                               vocabulary: config.dictation.vocabulary, digits: config.dictation.digits)
                // A reading that was cancelled half-way is taken again by the final one.
                guard !Task.isCancelled else { return }
                session = next
                add(text)
            } catch {
                NSLog("Beacon: live dictation: \(error)") // the final reading reports what is wrong
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }

    private func add(_ text: String) {
        if let typer { typer.type(text) } else if !text.isEmpty { panel.insert(text) }
    }

    /// The last words, and the end of the sentence.
    private func finishLive(_ recorder: Recorder) async throws {
        var session = session
        let text = try await session.step(recorder.recorded(from: session.offset), transcriber: transcriber, fillers: fillers,
                                          vocabulary: config.dictation.vocabulary, digits: config.dictation.digits, final: true)
        await TextInserter.modifiersReleased()
        guard !Task.isCancelled else { return }
        let typer = typer, whole = session.transcript.text, inPanel = startedInPanel
        end(whole.isEmpty ? .failed : .done)
        guard !whole.isEmpty else { return show("Didn't hear anything", hideAfter: 2) }
        if inPanel {
            // The end of a sentence would only get in the way of the search.
            let added = DictatedText.searchQuery(from: text)
            if !added.isEmpty { panel.insert((text.hasPrefix(" ") ? " " : "") + added) }
        } else if let typer {
            remember(whole)
            typer.type(text + (config.dictation.trailingSpace ? " " : ""))
            if !typer.waiting.isEmpty {
                TextInserter.copy(typer.waiting.trimmingCharacters(in: .whitespaces))
                show("You switched apps: the rest is copied, press ⌘V", hideAfter: 5)
            }
        }
    }

    /// Not when a password field is in front.
    private func remember(_ text: String) { if !IsSecureEventInputEnabled() { last = text } }

    /// Inserts the last dictation again, in case it went to the wrong place.
    func insertLast() {
        guard let last else { return show("Nothing dictated since Beacon started", hideAfter: 3) }
        Task {
            await TextInserter.modifiersReleased()
            // The app in front needs a moment to get its focus back from Beacon.
            try? await Task.sleep(for: .milliseconds(120))
            if !TextInserter.insert(last + (config.dictation.trailingSpace ? " " : "")) { show(TextInserter.notAllowed, hideAfter: 6) }
        }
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
                if let reading {
                    reading.cancel()
                    await reading.value
                    guard !Task.isCancelled else { return }
                    return try await finishLive(recorder)
                }
                // The model needs a moment of audio; anything shorter is an accidental press.
                let text = samples.count < Int(Recorder.sampleRate * 0.3) ? "" : clean(try await transcriber.transcribe(samples))
                await TextInserter.modifiersReleased()
                guard !Task.isCancelled else { return }
                end(text.isEmpty ? .failed : .done)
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
            return panel.insert(DictatedText.searchQuery(from: text))
        }
        // First, so that it isn't lost when inserting goes wrong.
        remember(text)
        if !TextInserter.insert(text + (config.dictation.trailingSpace ? " " : "")) { show(TextInserter.notAllowed, hideAfter: 6) }
    }

    private func cancel() {
        work?.cancel()
        end()
    }

    private func fail(_ message: String) {
        end(.failed)
        show("Dictation: \(message)", isError: true, hideAfter: 6)
    }

    /// Without an outcome the effect just disappears.
    private func end(_ outcome: CursorAura.Mode? = nil) {
        reading?.cancel()
        reading = nil
        typer = nil
        recorder?.stop()
        recorder = nil
        escape?.unregister()
        escape = nil
        hud.hide()
        if let outcome { aura.finish(outcome) } else { aura.hide() }
        becomeIdle()
    }

    private func becomeIdle() {
        state = .idle
        key.ended()
        onEnd?()
    }

    private func show(_ text: String, isError: Bool = false, at place: DictationHUD.Place = .pointer, hideAfter: TimeInterval? = nil) {
        hud.show(text, isError: isError, at: place, config: config, hideAfter: hideAfter)
    }
}
