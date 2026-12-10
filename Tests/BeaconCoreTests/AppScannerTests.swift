import Foundation
import Testing
@testable import BeaconCore

struct AppScannerTests {
    /// A temporary folder with Tools/One.app, which holds a helper app of its own.
    private func withApps(_ body: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("beacon-\(UUID().uuidString)")
        try fm.createDirectory(at: folder.appendingPathComponent("Tools/One.app/Contents/Helper.app"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        try body(folder)
    }

    @Test func aRootMayBeAnApp() throws {
        try withApps { folder in
            let app = folder.appendingPathComponent("Tools/One.app").path
            #expect(AppScanner.scan(roots: [app], maxDepth: 0) == [AppItem(name: "One", path: app)])
        }
    }

    @Test func anAppFoundTwiceIsListedOnce() throws {
        try withApps { folder in
            let app = folder.appendingPathComponent("Tools/One.app").path
            let link = folder.appendingPathComponent("Link.app").path
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: app)
            #expect(AppScanner.scan(roots: [folder.path, app], maxDepth: 2).count == 1)
            #expect(AppScanner.scan(roots: [app, folder.path], maxDepth: 2).map(\.path) == [app])
        }
    }

    @Test func aMissingAppIsIgnored() throws {
        try withApps { folder in
            #expect(AppScanner.scan(roots: [folder.appendingPathComponent("Two.app").path], maxDepth: 2).isEmpty)
        }
    }

    @Test func nothingInsideAnAppIsListed() throws {
        try withApps { folder in
            #expect(AppScanner.scan(roots: [folder.path], maxDepth: 5).map(\.name) == ["One"])
        }
    }
}
