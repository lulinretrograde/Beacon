import AVFoundation
import BeaconCore
import IOKit.audio

/// Records a microphone into memory as the 16 kHz mono samples the speech model takes. Only that one is
/// opened: opening the one in a headset would drop what you hear to the quality of a phone call.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let sampleRate = 16_000.0

    struct NoMicrophone: LocalizedError {
        var errorDescription: String? { "no microphone found" }
    }

    private let choice: MicrophoneChoice
    /// The loudness of the latest audio, 0...1, on the audio thread.
    private let onLevel: @Sendable (Float) -> Void

    /// Starting and stopping block, so they happen here, one after the other.
    private let control = DispatchQueue(label: "beacon.recorder.control", qos: .userInteractive)
    private let audio = DispatchQueue(label: "beacon.recorder.audio", qos: .userInteractive)
    private let session = AVCaptureSession()
    private var device: AVCaptureDevice?
    private var observers: [NSObjectProtocol] = []
    private var restarts = 0

    private let lock = NSLock()
    private var samples: [Float] = []
    private var isStopped = false

    init(_ choice: MicrophoneChoice, onLevel: @escaping @Sendable (Float) -> Void) {
        self.choice = choice
        self.onLevel = onLevel
    }

    /// Returns false when the microphone asked for isn't there and another one is used.
    func start() async throws -> Bool {
        try await withCheckedThrowingContinuation { done in
            control.async { done.resume(with: Result { try self.open() }) }
        }
    }

    /// What was recorded so far, from sample `start` on.
    func recorded(from start: Int = 0) -> [Float] {
        lock.withLock { Array(samples.dropFirst(start)) }
    }

    /// Stops and returns everything recorded; nothing is added after that.
    @discardableResult
    func stop() -> [Float] {
        let (all, wasStopped) = lock.withLock {
            defer { isStopped = true }
            return (samples, isStopped)
        }
        if !wasStopped { control.async { self.close() } }
        return all
    }

    // MARK: On the control queue

    private var stopped: Bool { lock.withLock { isStopped } }

    private func open() throws -> Bool {
        guard !stopped else { throw CancellationError() }
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: audio)
        guard session.canAddOutput(output) else { throw NoMicrophone() }
        session.addOutput(output)
        let found = try connect()

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: nil) { [weak self] note in
                let lost = (note.object as? AVCaptureDevice)?.uniqueID
                self?.control.async { if let self, lost == self.device?.uniqueID { self.goOn(without: lost) } }
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
                NSLog("Beacon: microphone: \(note.userInfo?[AVCaptureSessionErrorKey] ?? "unknown error")")
                self?.control.async { self?.goOn(without: nil) }
            },
        ]
        return found
    }

    /// Opens the microphone, instead of the one before if there was one.
    private func connect(without lost: String? = nil) throws -> Bool {
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            // The Mac's own is suspended while the lid is closed.
            .devices.filter { $0.isConnected && !$0.isSuspended && $0.uniqueID != lost }
        let all = devices.map { Microphone(id: $0.uniqueID, name: $0.localizedName, isBuiltIn: Self.isBuiltIn($0)) }
        let picked = choice.pick(from: all, defaultID: AVCaptureDevice.default(for: .audio)?.uniqueID)
        guard let device = devices.first(where: { $0.uniqueID == picked?.id }) else { throw NoMicrophone() }
        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        for old in session.inputs { session.removeInput(old) }
        let fits = session.canAddInput(input)
        if fits { session.addInput(input) }
        session.commitConfiguration()
        guard fits else { throw NoMicrophone() }
        self.device = device
        if !session.isRunning { session.startRunning() }
        guard session.isRunning else { throw NoMicrophone() }
        return !choice.isMissing(from: all)
    }

    /// The microphone went away: what was said so far stays, and another one takes over.
    private func goOn(without lost: String?) {
        // An error that comes back every time must not go on for ever.
        guard !stopped, restarts < 5 else { return }
        restarts += 1
        do { _ = try connect(without: lost) } catch { NSLog("Beacon: microphone changed: \(error)") }
    }

    private func close() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        if session.isRunning { session.stopRunning() }
        for input in session.inputs { session.removeInput(input) }
    }

    /// The one in a headset on the headphone jack counts as built in for macOS, but isn't the Mac's own.
    private static func isBuiltIn(_ device: AVCaptureDevice) -> Bool {
        device.transportType == Int32(kIOAudioDeviceTransportTypeBuiltIn) && device.uniqueID != "BuiltInHeadphoneInputDevice"
    }

    // MARK: On the audio queue

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let format = buffer.formatDescription?.audioStreamBasicDescription, let data = buffer.dataBuffer else { return }
        guard format.mSampleRate == Self.sampleRate, format.mChannelsPerFrame == 1, format.mBitsPerChannel == 32,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else {
            return NSLog("Beacon: unexpected audio format: \(format)")
        }
        let count = data.dataLength / MemoryLayout<Float>.size
        guard count > 0 else { return }
        var chunk = [Float](repeating: 0, count: count)
        guard CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: count * MemoryLayout<Float>.size, destination: &chunk) == noErr else { return }
        let isLate = lock.withLock {
            if !isStopped { samples.append(contentsOf: chunk) }
            return isStopped
        }
        guard !isLate else { return }
        let rms = sqrt(chunk.reduce(0) { $0 + $1 * $1 } / Float(count))
        // -50 dB (a quiet room) to -10 dB (loud speech).
        onLevel(min(1, max(0, (20 * log10(max(rms, 1e-6)) + 50) / 40)))
    }
}
