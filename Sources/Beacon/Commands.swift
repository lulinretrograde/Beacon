import AppKit
import BeaconCore

/// Beacon's own commands, listed among the apps when something is typed. With the menu bar icon
/// hidden they are the way to reach them.
enum Command: String, CaseIterable {
    case fillerWords = "Beacon Filler Words"
    case config = "Beacon Config"
    case lastDictation = "Last Dictation"
    case allowPasting = "Allow Pasting for Beacon"
    case reload = "Reload Beacon"
    case quit = "Quit Beacon"

    private static let scheme = "beacon-command:"

    var entry: Entry { .command(id: Self.scheme + rawValue, name: rawValue) }

    init?(id: String) {
        guard id.hasPrefix(Self.scheme) else { return nil }
        self.init(rawValue: String(id.dropFirst(Self.scheme.count)))
    }

    var symbol: String {
        switch self {
        case .fillerWords: "text.badge.minus"
        case .config: "gearshape"
        case .lastDictation: "text.quote"
        case .allowPasting: "hand.raised"
        case .reload: "arrow.clockwise"
        case .quit: "power"
        }
    }
}

extension Entry {
    /// The SF Symbol drawn for it; nil for apps, which have icons.
    var symbol: String? {
        switch self {
        case .app: nil
        case .command(let id, _): Command(id: id)?.symbol
        case .script(let script), .confirm(let script): script.symbol
        case .result: "equal.square"
        case .line: "text.alignleft"
        }
    }
}
