import Foundation
import Testing
@testable import BeaconCore

struct SettingsTests {
    let displays = SettingItem(name: "Displays", paneID: "com.apple.Displays")
    let fire = SettingItem(name: "Fire", pane: "Accessibility", paneID: "com.apple.AX", anchor: "AX_SOUND.Fire")
    let nightShift = SettingItem(name: "Night Shift options", pane: "Displays", paneID: "com.apple.Displays",
                                 anchor: "nightShiftSection", keywords: ["blue light", "warm", "evening"])

    func ranked(_ query: String, apps: [String]) -> [String] {
        let entries = [displays, fire, nightShift].map(Entry.setting) + apps.map { Entry.app(AppItem(name: $0, path: $0)) }
        return FuzzyMatcher.rank(entries, score: { $0.score(for: query) }).map(\.name)
    }

    @Test func appsComeFirst() {
        #expect(ranked("fire", apps: ["Firefox"]) == ["Firefox", "Fire"])
        #expect(ranked("disp", apps: ["Display Menu for Mac"]) == ["Display Menu for Mac", "Displays"])
        #expect(ranked("displays", apps: ["Displays Menu"]) == ["Displays", "Displays Menu"])
    }

    @Test func aPaneComesBeforeASettingNamedAlike() {
        let other = SettingItem(name: "Display", pane: "Accessibility", paneID: "com.apple.AX", anchor: "display")
        #expect(displays.score(for: "display")! > other.score(for: "display")!)
    }

    @Test func foundByKeywords() {
        #expect(ranked("night", apps: []) == ["Night Shift options"])
        #expect(ranked("blue light", apps: []) == ["Night Shift options"])
        #expect(ranked("even", apps: []) == ["Night Shift options"])
        #expect(ranked("ev", apps: []).isEmpty) // too short to mean a keyword
    }

    @Test func scatteredLettersFindNoSetting() {
        #expect(nightShift.score(for: "ngtopt") == nil)
        #expect(nightShift.score(for: "options night") != nil)
    }

    @Test func urls() {
        #expect(displays.url?.absoluteString == "x-apple.systempreferences:com.apple.Displays")
        let tcp = SettingItem(name: "IPv6", pane: "Network", paneID: "com.apple.Network", anchor: "Advanced Wi-Fi")
        #expect(tcp.url?.absoluteString == "x-apple.systempreferences:com.apple.Network?Advanced%20Wi-Fi")
    }

    @Test func parsesSearchTerms() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "main": ["localizableStrings": [["title": "", "index": "x"], ["title": "Wi\u{2011}Fi\u{a0}on", "index": "WLAN, wireless ,"]]],
            "broken": "text",
        ], format: .xml, options: 0)
        let found = SettingsScanner.parse(data)
        #expect(found.count == 1)
        #expect(found.first?.title == "Wi-Fi on" && found.first?.index == 1)
        #expect(found.first?.keywords == ["wlan", "wireless"])
        #expect(SettingsScanner.parse(Data("no plist".utf8)).isEmpty)
    }

    @Test func readsThisMac() {
        let found = SettingsScanner.scan(languages: ["en"])
        #expect(found.contains { $0.paneID == "com.apple.Keyboard-Settings.extension" && $0.pane == nil })
        #expect(Set(found.map(\.id)).count == found.count)
        let german = SettingsScanner.scan(languages: ["de-DE"])
        #expect(german.contains { $0.paneID == "com.apple.Keyboard-Settings.extension" && $0.pane == nil && $0.name == "Tastatur" })
        #expect(SettingsScanner.scan(folder: "/nowhere").isEmpty)
    }
}
