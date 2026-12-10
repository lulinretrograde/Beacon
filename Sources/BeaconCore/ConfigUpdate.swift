import Foundation

/// Adds settings that are new in this version to an older config file, with their comments,
/// and leaves everything that is already there as it is.
public enum ConfigUpdate {
    /// Every setting, as "section.key" or "key".
    public static var allSettings: [String] { defaultItems.map(\.name) }

    /// `text` with the missing settings added to their sections, except those in `known`: they were
    /// offered before, so whoever removed them meant it. Returns nil when there is nothing to add.
    public static func addingMissing(to text: String, known: Set<String> = []) -> String? {
        guard let old = try? TOML.parse(text), let before = try? Config.parse(text) else { return nil }
        let missing = defaultItems.filter { item in
            let node = item.section.map { old[$0]?[item.key] } ?? old[item.key]
            return node == nil && !known.contains(item.name)
        }
        guard !missing.isEmpty else { return nil }

        var lines = text.components(separatedBy: "\n")
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        var sections: [String?] = []
        for item in missing where !sections.contains(item.section) { sections.append(item.section) }
        for section in sections {
            let new = missing.filter { $0.section == section }.flatMap(\.lines)
            if let section, !lines.contains(where: { header(in: $0) == section }) {
                lines += [""] + (sectionComments[section] ?? []) + ["[\(section)]"] + new
            } else {
                let start = section.flatMap { s in lines.firstIndex { header(in: $0) == s } }.map { $0 + 1 } ?? 0
                var end = lines[start...].firstIndex { header(in: $0) != nil } ?? lines.count
                // Blank lines and comments above the next section belong to that one.
                while end > start, end < lines.count || lines[end - 1].isEmpty {
                    let line = lines[end - 1].trimmingCharacters(in: .whitespaces)
                    guard line.isEmpty || line.hasPrefix("#") else { break }
                    end -= 1
                }
                lines.insert(contentsOf: new, at: end)
            }
        }
        let result = lines.joined(separator: "\n") + "\n"
        // Never hand out a file that would change what the old one said.
        guard let parsed = try? TOML.parse(result), TOMLValue.merge(parsed, old) == parsed,
              (try? Config.parse(result)) == before else { return nil }
        return result
    }

    private struct Item {
        var section: String?
        var key: String
        var lines: [String]
        var name: String { section.map { "\($0).\(key)" } ?? key }
    }

    private static let parsed = parseDefaults()
    private static var defaultItems: [Item] { parsed.items }
    private static var sectionComments: [String: [String]] { parsed.sectionComments }

    /// Splits the documented defaults into settings, each with the comments above it.
    private static func parseDefaults() -> (items: [Item], sectionComments: [String: [String]]) {
        var items: [Item] = [], sectionComments: [String: [String]] = [:]
        var section: String?
        var comments: [String] = []
        var openArray = false
        for line in Config.defaultTOML.components(separatedBy: "\n") {
            if openArray {
                items[items.count - 1].lines.append(line)
                openArray = !line.hasPrefix("]")
            } else if line.hasPrefix("#") {
                comments.append(line)
            } else if let name = header(in: line) {
                section = name
                sectionComments[name] = comments
                comments = []
            } else if let equals = line.firstIndex(of: "=") {
                items.append(Item(section: section, key: line[..<equals].trimmingCharacters(in: .whitespaces), lines: comments + [line]))
                comments = []
                openArray = line.hasSuffix("[")
            } else {
                comments = []
            }
        }
        return (items, sectionComments)
    }

    /// The name of the table that `line` begins, e.g. "search" or "scripts.say".
    private static func header(in line: String) -> String? {
        guard line.trimmingCharacters(in: .whitespaces).hasPrefix("["), var table = try? TOML.parse(line) else { return nil }
        var path: [String] = []
        while let (key, value) = table.first {
            path.append(key)
            table = value.table ?? [:]
        }
        return path.joined(separator: ".")
    }
}
