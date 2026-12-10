import AVFoundation

/// Records the default microphone into memory as the 16 kHz mono samples the speech model takes.
/// Start and stop it on the main thread; audio arrives on a thread of its own.
final class Recorder: @unchecked Sendable {
    static let sampleRate = 16_000.0

    struct NoMicrophone: LocalizedError {
        var errorDescription: String? { "no microphone found" }
    }

    /// The loudness of the latest audio, 0...1, on the audio thread.
    private let onLevel: @Sendable (Float) -> Void
    private let engine = AVAudioEngine()
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    private var observer: NSObjectProtocol?
    private let lock = NSLock()
    private var samples: [Float] = []

    init(onLevel: @escaping @Sendable (Float) -> Void) { self.onLevel = onLevel }

    func start() throws {
        try startEngine()
        // The engine stops when the microphone changes, e.g. when headphones connect: go on with the new one.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                          object: engine, queue: .main) { [weak self] _ in
            guard let self, self.observer != nil else { return }
            self.engine.inputNode.removeTap(onBus: 0)
            do { try self.startEngine() } catch { NSLog("Beacon: microphone changed: \(error)") }
        }
    }

    /// What was recorded so far, from sample `start` on.
    func recorded(from start: Int = 0) -> [Float] {
        lock.withLock { Array(samples.dropFirst(start)) }
    }

    /// Stops and returns everything recorded.
    @discardableResult
    func stop() -> [Float] {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        return lock.withLock { samples }
    }

    private func startEngine() throws {
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let converter = AVAudioConverter(from: format, to: target) else { throw NoMicrophone() }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            self?.append(buffer, converter)
        }
        engine.prepare()
        do { try engine.start() } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer, _ converter: AVAudioConverter) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * Self.sampleRate / buffer.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var given = false
        // noDataNow, not endOfStream: the converter keeps its state for the next buffer.
        let status = converter.convert(to: out, error: nil) { _, inputStatus in
            inputStatus.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        guard status != .error, out.frameLength > 0, let data = out.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: data, count: Int(out.frameLength))
        lock.withLock { samples.append(contentsOf: chunk) }
        let rms = sqrt(chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count))
        // -50 dB (a quiet room) to -10 dB (loud speech).
        onLevel(min(1, max(0, (20 * log10(max(rms, 1e-6)) + 50) / 40)))
    }
}
