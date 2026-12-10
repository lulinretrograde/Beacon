import Foundation

public struct Microphone: Equatable, Sendable {
    public var id: String
    public var name: String
    /// The Mac's own, not one that is plugged in or wireless.
    public var isBuiltIn: Bool

    public init(id: String, name: String, isBuiltIn: Bool) {
        self.id = id; self.name = name; self.isBuiltIn = isBuiltIn
    }
}

/// Which microphone dictation listens to.
public enum MicrophoneChoice: Equatable, Sendable {
    case builtIn
    /// The one chosen in System Settings.
    case systemDefault
    /// Part of a name, in any case.
    case named(String)

    public init(_ setting: String) throws {
        let name = setting.trimmingCharacters(in: .whitespaces)
        switch name.lowercased() {
        case "": throw ConfigError("'dictation.microphone' is \"builtin\", \"default\" or part of a microphone's name")
        case "builtin": self = .builtIn
        case "default": self = .systemDefault
        default: self = .named(name)
        }
    }

    /// The one to use, nil when there is none at all. `defaultID` is the system's choice; it also stands
    /// in for a microphone that isn't there.
    public func pick(from all: [Microphone], defaultID: String?) -> Microphone? {
        let standard = all.first { $0.id == defaultID } ?? all.first
        switch self {
        case .builtIn: return all.first(where: \.isBuiltIn) ?? standard // a Mac mini has none
        case .systemDefault: return standard
        case .named(let name): return match(name, in: all, preferred: defaultID) ?? standard
        }
    }

    /// Whether the microphone asked for by name is missing. The other choices always mean something.
    public func isMissing(from all: [Microphone]) -> Bool {
        guard case .named(let name) = self else { return false }
        return match(name, in: all, preferred: nil) == nil
    }

    /// The full name wins over a part of it, then the system's choice, then the first.
    private func match(_ name: String, in all: [Microphone], preferred: String?) -> Microphone? {
        let found = all.filter { $0.name.range(of: name, options: .caseInsensitive) != nil }
        return found.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? found.first { $0.id == preferred } ?? found.first
    }
}
