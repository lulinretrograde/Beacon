import Testing
@testable import BeaconCore

struct HoldToTalkTests {
    /// Started by a press at 0 and recording.
    private func running() -> HoldToTalk {
        var key = HoldToTalk()
        #expect(key.pressed(at: 0) == .start)
        #expect(key.ready() == nil)
        return key
    }

    @Test func tapStartsAndTapStops() {
        var key = running()
        #expect(key.released(at: 0.1, hold: true) == nil)
        #expect(key.pressed(at: 3) == .stop)
        #expect(key.released(at: 3.1, hold: true) == nil)
    }

    @Test func holdingStopsOnRelease() {
        var key = running()
        #expect(key.released(at: 2, hold: true) == .stop)
    }

    @Test func theStoppingPressIgnoresItsRelease() {
        var key = running()
        #expect(key.released(at: 0.1, hold: true) == nil)
        #expect(key.pressed(at: 3) == .stop)
        #expect(key.released(at: 5, hold: true) == nil)
        key.ended()
        #expect(key.pressed(at: 6) == .start)
    }

    @Test func theStoppingPressMayOutlastTheDictation() {
        var key = running()
        _ = key.released(at: 0.1, hold: true)
        _ = key.pressed(at: 3)
        key.ended()
        #expect(key.released(at: 5, hold: true) == nil)
    }

    @Test func withoutHoldReleasesDoNothing() {
        var key = running()
        #expect(key.released(at: 2, hold: false) == nil)
        #expect(key.pressed(at: 3) == .stop)
    }

    @Test func aReleaseDuringPreparationIsRemembered() {
        var key = HoldToTalk()
        _ = key.pressed(at: 0)
        #expect(key.released(at: 0.5, hold: true) == nil)
        #expect(key.ready() == .stop)
    }

    @Test func aTapDuringPreparationGoesOn() {
        var key = HoldToTalk()
        _ = key.pressed(at: 0)
        #expect(key.released(at: 0.1, hold: true) == nil)
        #expect(key.ready() == nil)
        #expect(key.pressed(at: 1) == .stop)
    }

    @Test func aSecondPressDuringPreparationStops() {
        var key = HoldToTalk()
        _ = key.pressed(at: 0)
        _ = key.released(at: 0.1, hold: true)
        #expect(key.pressed(at: 0.2) == nil)
        #expect(key.ready() == .stop)
    }

    @Test func pressesWhileTranscribingDoNothing() {
        var key = running()
        _ = key.released(at: 2, hold: true)
        #expect(key.pressed(at: 2.1) == nil)
        #expect(key.released(at: 4, hold: true) == nil)
    }

    @Test func cancellingWhileHoldingIgnoresTheRelease() {
        var key = running()
        key.ended()
        #expect(key.released(at: 2, hold: true) == nil)
        #expect(key.pressed(at: 3) == .start)
    }

    @Test func theMenuHasNoRelease() {
        var key = HoldToTalk()
        #expect(key.pressed() == .start)
        #expect(key.ready() == nil)
        #expect(key.released(at: 100, hold: true) == nil)
        #expect(key.pressed() == .stop)
    }
}
