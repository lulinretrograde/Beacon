import Foundation

/// A shell command of the user's own, from `[scripts.id]` in the config.
public struct Script: Hashable, Sendable {
    /// What happens with what it prints.
    public enum Output: String, Sendable, CaseIterable { case none, copy, insert, show }

    public var id: String
    public var name: String
    /// Run by zsh. The typed text is `$1`; it is never put into the command itself.
    public var run: String
    public var symbol: String
    /// Asks for text first, with this placeholder.
    public var argument: String?
    public var output: Output
    public var confirm: Bool
    /// In seconds.
    public var timeout: Double

    static let keys: Set = ["name", "run", "symbol", "argument", "output", "confirm", "timeout"]

    /// Every script in the `scripts` table, by name.
    static func all(in table: TOMLValue?) throws -> [Script] {
        guard let table else { return [] }
        guard let scripts = table.table else { throw ConfigError("'scripts' has the wrong type: write [scripts.id]") }
        return try scripts.map { try Script(id: $0, $1) }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    init(id: String, _ value: TOMLValue) throws {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            throw ConfigError("'scripts.\(id)': use only letters, digits, - and _ after the dot")
        }
        guard let table = value.table else { throw ConfigError("'scripts.\(id)' has the wrong type: write [scripts.\(id)]") }
        for key in table.keys.sorted() where !Self.keys.contains(key) { throw ConfigError("unknown setting 'scripts.\(id).\(key)'") }

        func get<T>(_ key: String, _ cast: (TOMLValue) -> T?) throws -> T? {
            guard let node = table[key] else { return nil }
            guard let value = cast(node) else { throw ConfigError("'scripts.\(id).\(key)' has the wrong type") }
            return value
        }
        func text(_ key: String) throws -> String? {
            let text = try get(key, \.string)
            return text?.allSatisfy(\.isWhitespace) == true ? nil : text
        }
        guard let run = try text("run") else { throw ConfigError("'scripts.\(id).run' is missing") }
        self.id = id
        self.run = run
        name = try text("name") ?? id
        symbol = try text("symbol") ?? "terminal"
        argument = try text("argument")
        confirm = try get("confirm", \.bool) ?? false
        timeout = try get("timeout", \.double) ?? 30
        guard timeout > 0, timeout <= 86400 else { throw ConfigError("'scripts.\(id).timeout' goes from just above 0 to 86400 seconds") }
        let word = try get("output", \.string) ?? Output.none.rawValue
        guard let output = Output(rawValue: word) else {
            throw ConfigError("'scripts.\(id).output' is \"none\", \"copy\", \"insert\" or \"show\", not \"\(word)\"")
        }
        self.output = output
    }
}
