import Foundation

/// Decides what a press and a release of the dictation key mean. A short press starts, and the next one
/// stops; holding the key records until it is let go.
public struct HoldToTalk: Sendable {
    public enum Action: Equatable, Sendable { case start, stop }

    /// A press at least this long, in seconds, was held rather than tapped.
    public static let threshold = 0.35

    private enum Phase { case idle, starting(stop: Bool), running, stopping }
    private var phase = Phase.idle
    /// When the press that started the dictation began, while its key is still down.
    private var heldSince: Double?

    public init() {}

    /// Without a time the press has no release, as from a menu.
    public mutating func pressed(at time: Double? = nil) -> Action? {
        switch phase {
        case .idle:
            phase = .starting(stop: false)
            heldSince = time
            return .start
        case .starting, .running:
            return stop()
        case .stopping:
            return nil
        }
    }

    /// `hold` is whether holding the key counts at all.
    public mutating func released(at time: Double, hold: Bool) -> Action? {
        defer { heldSince = nil }
        guard hold, let heldSince, time - heldSince >= Self.threshold else { return nil }
        return stop()
    }

    /// The microphone is on. Returns stop when that was asked for in the meantime.
    public mutating func ready() -> Action? {
        guard case .starting(let stopped) = phase else { return nil }
        phase = stopped ? .stopping : .running
        return stopped ? .stop : nil
    }

    /// The dictation is over, however it ended.
    public mutating func ended() {
        phase = .idle
        heldSince = nil
    }

    private mutating func stop() -> Action? {
        heldSince = nil
        if case .running = phase {
            phase = .stopping
            return .stop
        }
        // Starting takes a moment: stop as soon as it is done, or nothing would stop it.
        if case .starting = phase { phase = .starting(stop: true) }
        return nil
    }
}
