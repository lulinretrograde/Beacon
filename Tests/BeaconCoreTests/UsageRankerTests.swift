import Foundation
import Testing
@testable import BeaconCore

struct UsageRankerTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func halvesAfterHalfLife() {
        var u = UsageRanker()
        u.recordLaunch("a", now: t0)
        let later = t0.addingTimeInterval(UsageRanker.halfLife)
        #expect(abs(u.score("a", now: later) - 0.5) < 1e-9)
    }

    @Test func launchesAccumulate() {
        var u = UsageRanker()
        u.recordLaunch("a", now: t0)
        u.recordLaunch("a", now: t0)
        #expect(u.score("a", now: t0) == 2)
    }

    @Test func boostStaysBelow900() {
        var u = UsageRanker()
        for _ in 0..<1000 { u.recordLaunch("a", now: t0) }
        #expect(u.boost("a", now: t0) < 900)
        #expect(u.boost("never", now: t0) == 0)
    }

    @Test func orderedPutsUsedFirst() {
        var u = UsageRanker()
        u.recordLaunch("c", now: t0)
        u.recordLaunch("b", now: t0)
        u.recordLaunch("b", now: t0)
        #expect(u.ordered(["a", "b", "c", "d"], now: t0) { $0 } == ["b", "c", "a", "d"])
    }

    @Test func roundTripsThroughDisk() throws {
        var u = UsageRanker()
        u.recordLaunch("/Applications/Safari.app", now: t0)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("beacon-usage-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try u.save(to: url)
        #expect(UsageRanker.load(from: url) == u)
    }
}
