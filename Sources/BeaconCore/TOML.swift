import Foundation

/// The subset of TOML a config file needs: tables, dotted table headers, strings, integers,
/// floats, booleans and (multi-line) arrays. No dates, inline tables or arrays of tables.
public indirect enum TOMLValue: Equatable, Sendable {
    case string(String)
    case integer(Int)
    case float(Double)
    case bool(Bool)
    case array([TOMLValue])
    case table([String: TOMLValue])

    public var string: String? { if case .string(let s) = self { return s }; return nil }
    public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var int: Int? { if case .integer(let i) = self { return i }; return nil }
    public var double: Double? {
        switch self {
        case .float(let d): return d
        case .integer(let i): return Double(i)
        default: return nil
        }
    }
    public var array: [TOMLValue]? { if case .array(let a) = self { return a }; return nil }
    public var table: [String: TOMLValue]? { if case .table(let t) = self { return t }; return nil }
    public subscript(key: String) -> TOMLValue? { table?[key] }

    /// Deep merge: tables merge key by key, anything else in `over` replaces `base`.
    public static func merge(_ base: [String: TOMLValue], _ over: [String: TOMLValue]) -> [String: TOMLValue] {
        var out = base
        for (k, v) in over {
            if case .table(let a) = out[k], case .table(let b) = v {
                out[k] = .table(merge(a, b))
            } else {
                out[k] = v
            }
        }
        return out
    }
}

public struct TOMLError: Error, CustomStringConvertible {
    public let line: Int
    public let message: String
    public var description: String { "line \(line): \(message)" }
}

public enum TOML {
    public static func parse(_ text: String) throws -> [String: TOMLValue] {
        var p = Parser(chars: Array(text))
        return try p.document()
    }

    private struct Parser {
        let chars: [Character]
        var i = 0
        var line = 1

        init(chars: [Character]) { self.chars = chars }

        var atEnd: Bool { i >= chars.count }
        var peek: Character? { atEnd ? nil : chars[i] }

        func fail(_ m: String) -> TOMLError { TOMLError(line: line, message: m) }

        mutating func advance() {
            if chars[i] == "\n" { line += 1 }
            i += 1
        }

        mutating func skipSpaces() {
            while let c = peek, c == " " || c == "\t" { advance() }
        }

        /// Spaces, newlines and comments, as allowed between array items.
        mutating func skipBlank() {
            while let c = peek {
                if c == " " || c == "\t" || c == "\n" || c == "\r" { advance() }
                else if c == "#" { while let d = peek, d != "\n" { advance() } }
                else { break }
            }
        }

        /// After a statement only a comment may follow on that line.
        mutating func endOfLine() throws {
            skipSpaces()
            if peek == "#" { while let d = peek, d != "\n" { advance() } }
            if peek == "\r" { advance() }
            guard atEnd || peek == "\n" else { throw fail("unexpected '\(peek!)'") }
            if !atEnd { advance() }
        }

        mutating func document() throws -> [String: TOMLValue] {
            var root: [String: TOMLValue] = [:]
            var path: [String] = []
            var defined = Set<[String]>()
            while true {
                skipBlank()
                guard let c = peek else { break }
                if c == "[" {
                    advance()
                    skipSpaces()
                    path = try keyPath()
                    skipSpaces()
                    guard peek == "]" else { throw fail("expected ']'") }
                    advance()
                    guard defined.insert(path).inserted else { throw fail("table [\(path.joined(separator: "."))] defined twice") }
                    try insert(&root, path, nil)
                    try endOfLine()
                } else {
                    let keys = try keyPath()
                    skipSpaces()
                    guard peek == "=" else { throw fail("expected '=' after key") }
                    advance()
                    skipSpaces()
                    let v = try value()
                    try insert(&root, path + keys, v)
                    try endOfLine()
                }
            }
            return root
        }

        /// Puts `value` at `path`, creating tables on the way; nil only ensures the table exists.
        func insert(_ table: inout [String: TOMLValue], _ path: [String], _ value: TOMLValue?) throws {
            guard let first = path.first else { return }
            if path.count == 1, let value {
                guard table[first] == nil else { throw fail("key '\(first)' defined twice") }
                table[first] = value
                return
            }
            var inner: [String: TOMLValue]
            switch table[first] {
            case nil: inner = [:]
            case .table(let t)?: inner = t
            default: throw fail("'\(first)' is not a table")
            }
            try insert(&inner, Array(path.dropFirst()), value)
            table[first] = .table(inner)
        }

        mutating func keyPath() throws -> [String] {
            var keys = [try key()]
            skipSpaces()
            while peek == "." {
                advance()
                skipSpaces()
                keys.append(try key())
                skipSpaces()
            }
            return keys
        }

        mutating func key() throws -> String {
            if peek == "\"" || peek == "'" { return try stringValue() }
            var s = ""
            while let c = peek, c.isLetter || c.isNumber || c == "_" || c == "-" { s.append(c); advance() }
            guard !s.isEmpty else { throw fail("expected a key") }
            return s
        }

        mutating func value() throws -> TOMLValue {
            guard let c = peek else { throw fail("expected a value") }
            switch c {
            case "\"", "'": return .string(try stringValue())
            case "[": return try arrayValue()
            case "t", "f": return try boolValue()
            default: return try numberValue()
            }
        }

        mutating func stringValue() throws -> String {
            let quote = chars[i]
            advance()
            var s = ""
            while true {
                guard let c = peek, c != "\n" else { throw fail("unterminated string") }
                advance()
                if c == quote { return s }
                if c == "\\" && quote == "\"" {
                    guard let e = peek else { throw fail("unterminated string") }
                    advance()
                    switch e {
                    case "n": s.append("\n")
                    case "t": s.append("\t")
                    case "r": s.append("\r")
                    case "\"": s.append("\"")
                    case "\\": s.append("\\")
                    case "u":
                        var hex = ""
                        for _ in 0..<4 { guard let h = peek else { break }; hex.append(h); advance() }
                        guard let n = UInt32(hex, radix: 16), let u = Unicode.Scalar(n) else { throw fail("bad \\u escape") }
                        s.append(Character(u))
                    default: throw fail("unknown escape '\\\(e)'")
                    }
                } else {
                    s.append(c)
                }
            }
        }

        mutating func arrayValue() throws -> TOMLValue {
            advance() // [
            var items: [TOMLValue] = []
            while true {
                skipBlank()
                if peek == "]" { advance(); return .array(items) }
                items.append(try value())
                skipBlank()
                if peek == "," { advance(); continue }
                guard peek == "]" else { throw fail("expected ',' or ']' in array") }
            }
        }

        mutating func boolValue() throws -> TOMLValue {
            for (word, v) in [("true", true), ("false", false)] where matches(word) {
                i += word.count
                return .bool(v)
            }
            throw fail("expected a value")
        }

        func matches(_ word: String) -> Bool {
            let w = Array(word)
            guard i + w.count <= chars.count else { return false }
            return Array(chars[i..<i + w.count]) == w
        }

        mutating func numberValue() throws -> TOMLValue {
            var s = ""
            while let c = peek, c.isNumber || "+-._eE".contains(c) { s.append(c); advance() }
            let clean = s.replacingOccurrences(of: "_", with: "")
            if let n = Int(clean) { return .integer(n) }
            if let d = Double(clean) { return .float(d) }
            throw fail(s.isEmpty ? "expected a value" : "bad number '\(s)'")
        }
    }
}
