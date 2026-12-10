import AppKit
import BeaconCore

/// Beacon's own commands, listed among the apps when something is typed. With the menu bar icon
/// hidden they are the way to reach them.
enum Command: String, CaseIterable {
    case fillerWords = "Beacon Filler Words"
    case config = "Beacon Config"
    case pasteLast = "Paste Last Dictation"
    case unlockHistory = "Unlock Dictation History"
    case historyPassword = "Set History Password"
    case clearHistory = "Clear Dictation History"
    case allowPasting = "Allow Pasting for Beacon"
    case reload = "Reload Beacon"
    case quit = "Quit Beacon"

    private static let scheme = "beacon-command:"

    var item: AppItem { AppItem(name: rawValue, path: Self.scheme + rawValue) }

    init?(_ item: AppItem) { self.init(path: item.path) }

    init?(path: String) {
        guard path.hasPrefix(Self.scheme) else { return nil }
        self.init(rawValue: String(path.dropFirst(Self.scheme.count)))
    }

    var symbol: String {
        switch self {
        case .fillerWords: "text.badge.minus"
        case .config: "gearshape"
        case .pasteLast: "doc.on.clipboard"
        case .unlockHistory: "lock.open"
        case .historyPassword: "key"
        case .clearHistory: "trash"
        case .allowPasting: "hand.raised"
        case .reload: "arrow.clockwise"
        case .quit: "power"
        }
    }
}
