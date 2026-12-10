import Foundation

/// Works out what is typed into the search field: + - * / ^, brackets and percentages.
/// Not NSExpression, which raises Objective-C exceptions on bad input; Swift can't catch those.
public enum Calculator {
    /// The result as text, or nil when `text` isn't a complete calculation.
    public static func result(of text: String, decimalSeparator: String = Locale.current.decimalSeparator ?? ".") -> String? {
        guard let value = value(of: text) else { return nil }
        // Rounded to 12 digits, which hides that 0.1 + 0.2 isn't quite 0.3.
        let digits = String(format: "%.12g", value == 0 ? 0 : value)
        return digits.replacingOccurrences(of: "e+", with: "e").replacingOccurrences(of: ".", with: decimalSeparator)
    }

    static func value(of text: String) -> Double? {
        // Nobody types this much, and it is tried again on every key.
        guard text.utf8.count <= 500 else { return nil }
        var parser = Parser(characters: text.filter { !$0.isWhitespace || $0.isNewline })
        // "1 2" isn't 12.
        guard !hasSplitNumber(text), let value = parser.sum(), parser.isAtEnd, parser.hasOperator else { return nil }
        return value.number
    }

    private static func hasSplitNumber(_ text: String) -> Bool {
        let parts = text.split(whereSeparator: \.isWhitespace)
        func isNumber(_ c: Character?) -> Bool { c.map { "0123456789.,".contains($0) } ?? false }
        return zip(parts, parts.dropFirst()).contains { isNumber($0.last) && isNumber($1.first) }
    }

    private struct Value {
        var number: Double
        /// Written with a percent sign. What "50 + 20%" means depends on whom you ask, so it has no result.
        var isPercentage = false
    }

    /// One method per level of precedence; each returns nil when the text doesn't fit.
    private struct Parser {
        let characters: [Character]
        var position = 0
        var depth = 0
        var hasOperator = false

        init(characters: String) { self.characters = Array(characters) }

        var isAtEnd: Bool { position == characters.count }
        var next: Character? { isAtEnd ? nil : characters[position] }

        mutating func take(_ options: String) -> Character? {
            guard let c = next, options.contains(c) else { return nil }
            position += 1
            return c
        }

        mutating func sum() -> Value? {
            guard var left = product() else { return nil }
            while let sign = take("+-−") {
                guard let right = product(), !left.isPercentage, !right.isPercentage else { return nil }
                hasOperator = true
                let result = sign == "+" ? left.number + right.number : left.number - right.number
                // What is left of 0.1 + 0.2 - 0.3 is only a rounding error.
                let isNoise = abs(result) < 1e-15 * max(abs(left.number), abs(right.number))
                left = Value(number: isNoise ? 0 : result)
                guard result.isFinite else { return nil }
            }
            return left
        }

        mutating func product() -> Value? {
            guard var left = signed() else { return nil }
            while let sign = take("*×/÷") {
                guard let right = signed() else { return nil }
                hasOperator = true
                let divides = sign == "/" || sign == "÷"
                if divides, right.number == 0 { return nil }
                left = Value(number: divides ? left.number / right.number : left.number * right.number)
                guard left.number.isFinite else { return nil }
            }
            return left
        }

        /// A minus binds less than a power: -2^2 is -4.
        mutating func signed() -> Value? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 100 else { return nil } // every way to nest goes through here
            guard take("-−") != nil else { return power() }
            guard var value = signed() else { return nil }
            value.number = -value.number
            return value
        }

        /// From the right: 2^3^2 is 2^9.
        mutating func power() -> Value? {
            guard let base = percentage() else { return nil }
            guard take("^") != nil else { return base }
            guard let exponent = signed() else { return nil }
            hasOperator = true
            let result = pow(base.number, exponent.number)
            return result.isFinite ? Value(number: result) : nil
        }

        mutating func percentage() -> Value? {
            guard let value = primary() else { return nil }
            guard take("%") != nil else { return Value(number: value) }
            hasOperator = true
            return Value(number: value / 100, isPercentage: true)
        }

        mutating func primary() -> Double? {
            if take("(") != nil {
                guard let inner = sum(), take(")") != nil else { return nil }
                return inner.number
            }
            var digits = ""
            while let c = take("0123456789") { digits.append(c) }
            if take(".,") != nil {
                digits.append(".")
                let whole = digits.count
                while let c = take("0123456789") { digits.append(c) }
                guard digits.count > whole else { return nil }
            }
            return Double(digits).flatMap { $0.isFinite ? $0 : nil }
        }
    }
}
