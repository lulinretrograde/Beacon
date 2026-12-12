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
}
