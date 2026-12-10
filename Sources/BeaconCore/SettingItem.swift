import Foundation

/// A pane of System Settings, or one setting in a pane.
public struct SettingItem: Hashable, Sendable {
    public let name: String
    /// The pane a setting is in; nil for a pane itself.
    public let pane: String?
    /// The pane's bundle, which also has the icon.
    public let paneID: String
    public let panePath: String
    /// The type that has the icon instead, if the bundle has none.
    public let iconType: String?
    /// The place in the pane that System Settings jumps to.
    public let anchor: String?
    /// Tells settings with the same anchor apart. Not the name, which depends on the language.
    public let index: Int
    /// Other words to find it by, in lower case.
    public let keywords: [String]

    public init(name: String, pane: String? = nil, paneID: String, panePath: String = "", iconType: String? = nil,
                anchor: String? = nil, index: Int = 0, keywords: [String] = []) {
        self.name = name
        self.pane = pane
        self.paneID = paneID
        self.panePath = panePath
        self.iconType = iconType
        self.anchor = anchor
        self.index = index
        self.keywords = keywords
    }

    public var id: String { "beacon-setting:" + paneID + (anchor.map { "?\($0)#\(index)" } ?? "") }

    /// Opens it in System Settings.
    public var url: URL? {
        // Anchors can have spaces and slashes: "Advanced Wi-Fi", "TCP/IP".
        let place = anchor?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        return URL(string: "x-apple.systempreferences:" + paneID + (place.map { "?" + $0 } ?? ""))
    }

    /// Like `FuzzyMatcher.score`, but an app that matches as well as a pane comes first. There are hundreds of
    /// settings, with names such as "Fire" and "Text", so they rank more than a tier lower (Firefox stays above "Fire"),
    /// and letters scattered over a long name are no match.
    public func score(for query: String) -> Int? {
        let penalty = pane == nil ? 100 : 1200
        if let score = FuzzyMatcher.score(query, name) {
            let isScattered = score <= FuzzyMatcher.subsequence && score > FuzzyMatcher.anyOrder
            if pane == nil || !isScattered { return score - penalty }
        }
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { return nil }
        if keywords.contains(q) { return FuzzyMatcher.substring - penalty / 10 }
        if keywords.contains(where: { $0.hasPrefix(q) }) { return FuzzyMatcher.subsequence - penalty / 10 }
        return nil
    }
}
