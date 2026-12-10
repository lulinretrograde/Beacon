import BeaconCore
import FluidAudio
import Foundation

/// Speech to text on this Mac with Parakeet Ultra: NVIDIA's Parakeet TDT 0.6B v3, trained further by
/// Moondream. It recognizes 25 European languages by itself, so there is no language to set.
actor Transcriber {
    private static let version = AsrModelVersion.ultra
    private var loading: Task<AsrManager, Error>?
    /// Corrects names in `transcribe` and `words` once it has a vocabulary; not in files.
    let booster = VocabularyBooster()

    static var isDownloaded: Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    /// Fetches the model; `progress` gets the fraction done, on any thread.
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await AsrModels.download(version: version) { progress($0.fractionCompleted) }
    }

    /// Loads the model into memory, where it stays. Safe to call again.
    @discardableResult
    func load() async throws -> AsrManager {
        if let loading { return try await loading.value }
        let task = Task {
            let manager = AsrManager()
            try await manager.loadModels(try await AsrModels.downloadAndLoad(version: Self.version))
            return manager
        }
        loading = task
        do { return try await task.value } catch {
            loading = nil
            throw error
        }
    }

    /// `samples` are 16 kHz mono.
    func transcribe(_ samples: [Float]) async throws -> String {
        let manager = try await load()
        var state = TdtDecoderState.make()
        let result = try await manager.transcribe(samples, decoderState: &state)
        let corrections = await booster.corrections(for: result, samples: samples)
        return Self.clean(corrections.isEmpty ? result.text
            : WordCorrection.apply(corrections, to: Self.words(in: result)).map(\.text).joined(separator: " "))
    }

    /// The same, word by word, with the times in seconds.
    func words(_ samples: [Float]) async throws -> [LiveWord] {
        let manager = try await load()
        var state = TdtDecoderState.make()
        let result = try await manager.transcribe(samples, decoderState: &state)
        return WordCorrection.apply(await booster.corrections(for: result, samples: samples), to: Self.words(in: result))
    }

    private static func words(in result: ASRResult) -> [LiveWord] {
        buildWordTimings(from: result.tokenTimings ?? []).map { LiveWord($0.word, start: $0.startTime, end: $0.endTime) }
    }

    func transcribe(_ file: URL) async throws -> String {
        let manager = try await load()
        var state = TdtDecoderState.make()
        return Self.clean(try await manager.transcribe(file, decoderState: &state).text)
    }

    private static func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
