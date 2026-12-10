import Carbon.HIToolbox
import BeaconCore

/// A system-wide shortcut registered with Carbon, which needs no Accessibility permission.
/// Holding the keys down fires once, not once per key repeat.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private let id: UInt32

    private static var actions: [UInt32: () -> Void] = [:]
    private static var releases: [UInt32: () -> Void] = [:]
    /// When the key event being handled happened, in seconds since the Mac started. Beacon may get to it late.
    private(set) static var eventTime = 0.0
    private static var down: Set<UInt32> = []
    private static var lastID: UInt32 = 0
    private static var handler: EventHandlerRef?

    /// `release` runs when the keys are let go.
    init?(_ combo: KeyCombo, release: (() -> Void)? = nil, action: @escaping () -> Void) {
        Self.installHandler()
        Self.lastID += 1
        id = Self.lastID

        var mods: UInt32 = 0
        if combo.modifiers.contains(.command) { mods |= UInt32(cmdKey) }
        if combo.modifiers.contains(.option) { mods |= UInt32(optionKey) }
        if combo.modifiers.contains(.control) { mods |= UInt32(controlKey) }
        if combo.modifiers.contains(.shift) { mods |= UInt32(shiftKey) }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4243_4E48), id: id) // "BCNH"
        let status = RegisterEventHotKey(UInt32(combo.keyCode), mods, hotKeyID, GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, ref != nil else { return nil }
        Self.actions[id] = action
        Self.releases[id] = release
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        Self.actions[id] = nil
        Self.releases[id] = nil
        Self.down.remove(id)
    }

    private static func installHandler() {
        guard handler == nil else { return }
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let id = hotKeyID.id, time = GetEventTime(event)
            MainActor.assumeIsolated {
                HotKey.eventTime = time
                if pressed {
                    if HotKey.down.insert(id).inserted { HotKey.actions[id]?() }
                } else if HotKey.down.remove(id) != nil {
                    HotKey.releases[id]?()
                }
            }
            return noErr
        }, specs.count, &specs, nil, &handler)
    }

    /// Whether Spotlight's own "Show Spotlight search" shortcut is on and set to cmd+space.
    /// macOS keeps it as symbolic hotkey 64; with no entry the system default (on, cmd+space) applies.
    static func spotlightOwnsCmdSpace() -> Bool {
        guard let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
              let entry = all["64"] as? [String: Any] else { return true }
        let enabled = (entry["enabled"] as? Bool) ?? ((entry["enabled"] as? Int) == 1)
        guard enabled else { return false }
        let params = ((entry["value"] as? [String: Any])?["parameters"] as? [Int]) ?? []
        // parameters: [character, virtual key code, modifier mask]; 49 = space, 1048576 = command
        return params.count < 3 || (params[1] == 49 && params[2] == 1_048_576)
    }
}
