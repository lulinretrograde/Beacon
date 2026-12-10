import Foundation
import IOKit.ps

/// Finds what System Settings can show. Each pane is an extension that comes with the terms
/// its settings are searched by, in every language.
public enum SettingsScanner {
    public static let folder = "/System/Library/ExtensionKit/Extensions"

    /// Panes that are there only with certain devices or accounts, or that can't be opened by themselves.
    static let hidden: Set<String> = [
        "com.apple.CD-DVD-Settings.extension", "com.apple.ClassKit-Settings.extension",
        "com.apple.Classroom-Settings.extension", "com.apple.FollowUpSettings.FollowUpSettingsExtension",
        "com.apple.Game-Controller-Settings.extension", "com.apple.HeadphoneSettings", "com.apple.Touch-Settings.extension",
    ]

    typealias Term = (anchor: String, index: Int, title: String, keywords: [String])

    /// Every pane, by name, then the settings in them.
    public static func scan(folder: String = folder, languages: [String] = Locale.preferredLanguages) -> [SettingItem] {
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)) ?? []
        var panes: [SettingItem] = [], settings: [SettingItem] = []
        for file in files where file.pathExtension == "appex" {
            guard let (pane, inside) = read(file, languages) else { continue }
            panes.append(pane)
            settings += inside
        }
        func byName(_ a: SettingItem, _ b: SettingItem) -> Bool {
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
        return panes.sorted(by: byName) + settings.sorted(by: byName)
    }

    private static func read(_ file: URL, _ languages: [String]) -> (SettingItem, [SettingItem])? {
        guard let bundle = Bundle(url: file), let id = bundle.bundleIdentifier, !hidden.contains(id),
              let info = bundle.infoDictionary,
              let ext = info["EXAppExtensionAttributes"] as? [String: Any],
              ext["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
              let attributes = ext["SettingsExtensionAttributes"] as? [String: Any],
              attributes["allowsXAppleSystemPreferencesURLScheme"] as? Bool == true else { return nil }
        let localizations = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: languages)
        func text(_ key: String, _ table: String) -> String? { localized(key, table, bundle, localizations) }
        var name = text("CFBundleDisplayName", "InfoPlist") ?? info["CFBundleDisplayName"] as? String
            ?? file.deletingPathExtension().lastPathComponent
        var iconType: String?
        if id == "com.apple.Battery-Settings.extension" { // what it is called and looks like depends on the Mac
            let hasBattery = hasBattery
            name = text(hasBattery ? "BATTERY_PREF_TITLE" : "ENERGY_SAVER_PREF_TITLE", "Localizable") ?? (hasBattery ? "Battery" : "Energy")
            iconType = hasBattery ? "com.apple.graphic-icon.battery" : "com.apple.graphic-icon.energy"
        }
        name = plain(name)
        let found = terms(bundle, attributes["searchTermsFileName"] as? String, localizations)

        var keywords: [String] = [], settings: [SettingItem] = []
        for (anchor, index, title, words) in found {
            // The pane says the same and is listed already.
            if title.lowercased() == name.lowercased() { keywords += words; continue }
            settings.append(SettingItem(name: title, pane: name, paneID: id, panePath: file.path, iconType: iconType,
                                        anchor: anchor, index: index, keywords: words))
        }
        return (SettingItem(name: name, paneID: id, panePath: file.path, iconType: iconType, keywords: keywords), settings)
    }

    private static var hasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return sources.contains {
            let source = IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
            return source?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
    }

    /// A text in the first of the languages that has it. A bundle that is asked itself goes by the languages
    /// Beacon has, which is only English.
    private static func localized(_ key: String, _ table: String, _ bundle: Bundle, _ localizations: [String]) -> String? {
        // macOS keeps all languages in one file, each with a table of its own.
        let all = bundle.url(forResource: table, withExtension: "loctable").flatMap { NSDictionary(contentsOf: $0) }
        for language in localizations {
            if let text = (all?[language] as? [String: Any])?[key] as? String { return text }
            let strings = bundle.url(forResource: table, withExtension: "strings", subdirectory: nil, localization: language)
            if let text = strings.flatMap({ NSDictionary(contentsOf: $0) })?[key] as? String { return text }
        }
        return nil
    }

    private static func terms(_ bundle: Bundle, _ file: String?, _ localizations: [String]) -> [Term] {
        guard let file else { return [] }
        let urls = localizations.compactMap {
            bundle.url(forResource: file, withExtension: "searchTerms", subdirectory: nil, localization: $0)
        }
        guard let url = urls.first ?? bundle.url(forResource: file, withExtension: "searchTerms"),
              let data = try? Data(contentsOf: url) else { return [] }
        return parse(data)
    }

    /// Reads a .searchTerms file: for each anchor, titles with the words that find them.
    static func parse(_ data: Data) -> [Term] {
        guard let anchors = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [] }
        return anchors.sorted { $0.key < $1.key }.flatMap { anchor, value -> [Term] in
            let strings = (value as? [String: Any])?["localizableStrings"] as? [[String: Any]] ?? []
            return strings.enumerated().compactMap { index, string -> Term? in
                guard let title = (string["title"] as? String).map(plain), !title.isEmpty else { return nil }
                let words = (string["index"] as? String ?? "").split(whereSeparator: { ",،、，".contains($0) })
                    .map { plain(String($0)).lowercased() }.filter { !$0.isEmpty }
                return (anchor, index, title, words)
            }
        }
    }

    /// "Wi‑Fi" is written with a hyphen and spaces that nobody types.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2011}", with: "-").replacingOccurrences(of: "\u{a0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
