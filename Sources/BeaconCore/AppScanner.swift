import Foundation

/// One launchable application bundle.
public struct AppItem: Hashable, Sendable {
    public let name: String
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

public enum AppScanner {
    /// Collects `.app` bundles below each root, never looking inside a bundle,
    /// down to `maxDepth` folder levels. Symlinked duplicates are listed once.
    public static func scan(roots: [String], maxDepth: Int) -> [AppItem] {
        let fm = FileManager.default
        var seen = Set<String>()
        var found: [AppItem] = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]

        func visit(_ folder: URL, depth: Int) {
            guard let children = try? fm.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
            ) else { return }
            for child in children {
                let values = try? child.resourceValues(forKeys: keys)
                if child.pathExtension == "app" {
                    let canonical = child.resolvingSymlinksInPath().path
                    guard seen.insert(canonical).inserted else { continue }
                    found.append(AppItem(name: child.deletingPathExtension().lastPathComponent, path: child.path))
                    continue
                }
                guard depth < maxDepth else { continue }
                var isFolder = values?.isDirectory == true
                if values?.isSymbolicLink == true {
                    var dir: ObjCBool = false
                    isFolder = fm.fileExists(atPath: child.path, isDirectory: &dir) && dir.boolValue
                }
                if isFolder { visit(child, depth: depth + 1) }
            }
        }

        for root in roots {
            visit(URL(fileURLWithPath: (root as NSString).expandingTildeInPath, isDirectory: true), depth: 0)
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
