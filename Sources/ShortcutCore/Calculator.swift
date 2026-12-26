import Foundation

/// The result of a calculation written as text, such as 12*8, √(9+16), 15% di 80, or sin(30).
public struct Calculation: Equatable, Sendable {
    public enum Angle: Sendable { case degrees, radians }

    public let value: Double
    /// How the angles were read, when there are any.
    public let angle: Angle?

    /// Nil when the text is not a complete calculation, or when it has no real result.
    public init?(_ text: String, locale: Locale = .current) {
        guard text.count <= 200 else { return nil }
        var reader = CalculationReader(text, locale: locale)
        guard let value = try? reader.read(), value.isFinite else { return nil }
        self.value = value == 0 ? 0 : value
        angle = reader.angle
    }

    public func formatted(locale: Locale = .current) -> String {
        text(locale: locale, grouping: true)
    }

    /// Without the separators of the thousands, which other apps may not understand.
    public func copied(locale: Locale = .current) -> String {
        text(locale: locale, grouping: false)
    }

    private func text(locale: Locale, grouping: Bool) -> String {
        let size = abs(value)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = size != 0 && (size >= 1e15 || size < 1e-9) ? .scientific : .decimal
        formatter.usesGroupingSeparator = grouping
        formatter.usesSignificantDigits = true
        // One digit less than a Double holds, so 0.1 + 0.2 is 0.3.
        formatter.maximumSignificantDigits = 15
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

/// Reads a calculation from left to right. Each function handles what binds tighter than the one before.
private struct CalculationReader {
    private struct NotACalculation: Error {}

    private enum Function {
        case squareRoot, cubeRoot, sine, cosine, tangent, arcsine, arccosine, arctangent
        case naturalLogarithm, logarithm, exponential, absolute, round, floor, ceiling

        /// The names are in English, Italian, and Spanish.
        static let names: [String: Function] = [
            "sqrt": .squareRoot, "root": .squareRoot, "radice": .squareRoot, "raiz": .squareRoot,
            "cbrt": .cubeRoot,
            "sin": .sine, "sen": .sine, "cos": .cosine, "tan": .tangent, "tg": .tangent,
            "asin": .arcsine, "arcsin": .arcsine, "arcsen": .arcsine,
            "acos": .arccosine, "arccos": .arccosine,
            "atan": .arctangent, "arctan": .arctangent, "arctg": .arctangent,
            "ln": .naturalLogarithm, "log": .logarithm, "exp": .exponential,
            "abs": .absolute, "round": .round, "floor": .floor, "ceil": .ceiling
        ]
        /// Words after the name of a root that say which one it is.
        static let rootKinds: [String: Function] = [
            "quadrata": .squareRoot, "cuadrada": .squareRoot, "cubica": .cubeRoot
        ]

        var takesTwoValues: Bool { self == .squareRoot || self == .logarithm }
        var readsAnAngle: Bool { self == .sine || self == .cosine || self == .tangent }
        var givesAnAngle: Bool { self == .arcsine || self == .arccosine || self == .arctangent }
    }

    private static let connectors: Set<String> = ["di", "de", "del", "of"]
    private static let degree = Double.pi / 180

    private(set) var angle: Calculation.Angle?
    private let characters: [Character]
    private let decimalIsComma: Bool
    private var index = 0
    /// How many operations were read: a number alone is not a calculation.
    private var operations = 0
    private var foundPi = false
    private var commaSeparatesValues = false

    init(_ text: String, locale: Locale) {
        characters = Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil))
        decimalIsComma = locale.decimalSeparator == ","
    }

    mutating func read() throws -> Double {
        let value = try sum()
        skipSpaces()
        guard index == characters.count, operations > 0 else { throw NotACalculation() }
        return value
    }

    // MARK: Operations

    private mutating func sum() throws -> Double {
        var total = try product().value
        while let sign = take(["+", "-", "−", "–"]) {
            operations += 1
            let next = try product()
            // 200 + 10% adds ten percent of 200.
            let amount = next.isPercentage ? total * next.value : next.value
            total += sign == "+" ? amount : -amount
        }
        return total
    }

    private mutating func product() throws -> (value: Double, isPercentage: Bool) {
        var (value, isPercentage) = try signed()
        while true {
            if take(["*", "×", "·"]) != nil || takeWord(["x"]) || (isPercentage && takeWord(Self.connectors)) {
                value *= try signed().value
            } else if take(["/", "÷", ":"]) != nil {
                value /= try signed().value
            } else if takeWord(["mod"]) {
                let divisor = try signed().value
                value = value.truncatingRemainder(dividingBy: divisor)
            } else if startsFactor {
                value *= try power().value
            } else {
                return (value, isPercentage)
            }
            isPercentage = false
            operations += 1
        }
    }

    /// 2pi, 2(3+4), and (1+2)(3+4) are multiplications too, but 2 3 is not.
    private var startsFactor: Bool {
        mutating get {
            let closesBracket = index > 0 && characters[index - 1] == ")"
            skipSpaces()
            guard let next = peek else { return false }
            return next == "(" || next == "√" || next == "∛" || next.isLetter || (closesBracket && next.isNumber)
        }
    }

    private mutating func signed() throws -> (value: Double, isPercentage: Bool) {
        var isNegative = false
        while let sign = take(["+", "-", "−", "–"]) {
            if sign != "+" { isNegative.toggle() }
        }
        let (value, isPercentage) = try power()
        return (isNegative ? -value : value, isPercentage)
    }

    private mutating func power() throws -> (value: Double, isPercentage: Bool) {
        let (base, isPercentage) = try completed()
        guard take(["^"]) != nil || takePair("*") else { return (base, isPercentage) }
        operations += 1
        return (pow(base, try signed().value), false)
    }

    /// A value with what follows it: 5!, 20%, 3², 30°.
    private mutating func completed() throws -> (value: Double, isPercentage: Bool) {
        var value = try single()
        var isPercentage = false
        while let mark = take(["!", "%", "²", "³", "°"]) {
            isPercentage = mark == "%"
            switch mark {
            case "!":
                guard value >= 0, value <= 170, value == value.rounded() else { throw NotACalculation() }
                value = stride(from: 1, through: value, by: 1).reduce(1, *)
            case "%": value /= 100
            case "²": value *= value
            case "³": value *= value * value
            default: continue
            }
            operations += 1
        }
        return (value, isPercentage)
    }

    private mutating func single() throws -> Double {
        if take(["("]) != nil { return try bracketed(commaSeparates: false)[0] }
        if take(["√"]) != nil { return try apply(.squareRoot) }
        if take(["∛"]) != nil { return try apply(.cubeRoot) }
        guard let next = peek else { throw NotACalculation() }
        return next.isLetter ? try named() : try number()
    }

    // MARK: Functions

    private mutating func named() throws -> Double {
        let word = takeLetters()
        switch word {
        case "π", "pi":
            foundPi = true
            return .pi
        case "e": return M_E
        case "square", "cube":
            guard takeWord(["root"]) else { throw NotACalculation() }
            return try apply(word == "square" ? .squareRoot : .cubeRoot)
        default: break
        }
        guard var function = Function.names[word] else { throw NotACalculation() }
        if function == .squareRoot, let kind = Function.rootKinds.first(where: { takeWord([$0.key]) }) {
            function = kind.value
        }
        if function == .logarithm, let base = takeBase() { return try apply(function, second: base) }
        return try apply(function)
    }

    /// The 2 of log2(8), which is not the value of the logarithm.
    private mutating func takeBase() -> Double? {
        for (digits, base) in [("10", 10.0), ("2", 2.0)] {
            let end = index + digits.count
            guard end < characters.count, String(characters[index..<end]) == digits,
                  characters[end] == "(" || characters[end] == " " else { continue }
            index = end
            return base
        }
        return nil
    }

    private mutating func apply(_ function: Function, second fixed: Double? = nil) throws -> Double {
        operations += 1
        _ = takeWord(Self.connectors)
        let hadPi = foundPi
        foundPi = false
        let values = take(["("]) != nil
            ? try bracketed(commaSeparates: function.takesTwoValues && !decimalIsComma)
            : [try signed().value]
        let isInRadians = foundPi
        foundPi = hadPi || isInRadians
        guard values.count == 1 || (values.count == 2 && function.takesTwoValues && fixed == nil) else {
            throw NotACalculation()
        }
        if function.readsAnAngle { angle = isInRadians ? .radians : .degrees }
        if function.givesAnAngle { angle = .degrees }

        let value = values[0]
        let second = values.count == 2 ? values[1] : fixed
        let turn = isInRadians ? value : value * Self.degree
        switch function {
        case .squareRoot: return try root(of: value, degree: second ?? 2)
        case .cubeRoot: return cbrt(value)
        case .sine: return clean(sin(turn))
        case .cosine: return clean(cos(turn))
        case .tangent:
            // A right angle has no tangent, but its cosine is not exactly zero for a computer.
            guard clean(cos(turn)) != 0 else { throw NotACalculation() }
            return clean(tan(turn))
        case .arcsine: return clean(asin(value) / Self.degree)
        case .arccosine: return clean(acos(value) / Self.degree)
        case .arctangent: return clean(atan(value) / Self.degree)
        case .naturalLogarithm: return log(value)
        case .logarithm:
            guard let second, second != 10 else { return log10(value) }
            return second == 2 ? log2(value) : log(value) / log(second)
        case .exponential: return exp(value)
        case .absolute: return abs(value)
        case .round: return value.rounded()
        case .floor: return value.rounded(.down)
        case .ceiling: return value.rounded(.up)
        }
    }

    private func root(of value: Double, degree: Double) throws -> Double {
        guard degree != 0 else { throw NotACalculation() }
        if degree == 2 { return value.squareRoot() }
        let isOdd = abs(degree.truncatingRemainder(dividingBy: 2)) == 1
        let result = value < 0 && isOdd ? -pow(-value, 1 / degree) : pow(value, 1 / degree)
        // The root of 32 of degree 5 is 2, not 2.0000000000000004.
        return pow(result.rounded(), degree) == value ? result.rounded() : result
    }

    /// Removes what a computer adds to round results, such as 0.49999999999999994 for sin(30).
    private func clean(_ value: Double) -> Double {
        (value * 1e14).rounded() / 1e14
    }

    /// The values up to the closing bracket. The opening one was already read.
    private mutating func bracketed(commaSeparates: Bool) throws -> [Double] {
        let outer = commaSeparatesValues
        commaSeparatesValues = commaSeparates
        defer { commaSeparatesValues = outer }
        var values = [try sum()]
        while take(commaSeparates ? [";", ","] : [";"]) != nil { values.append(try sum()) }
        guard take([")"]) != nil else { throw NotACalculation() }
        return values
    }

    // MARK: Numbers

    private mutating func number() throws -> Double {
        let start = index
        func isDigit(_ offset: Int) -> Bool {
            characters.indices.contains(offset) && ("0"..."9").contains(characters[offset])
        }
        while isDigit(index) || (isSeparator(index) && isDigit(index + 1)) { index += 1 }
        guard index > start, var digits = plainDigits(String(characters[start..<index])) else { throw NotACalculation() }

        if index < characters.count, characters[index] == "e" {
            let sign = index + 1 < characters.count && "+-".contains(characters[index + 1]) ? 1 : 0
            var end = index + 1 + sign
            if isDigit(end) {
                while isDigit(end) { end += 1 }
                digits += String(characters[index..<end])
                index = end
            }
        }
        guard let value = Double(digits) else { throw NotACalculation() }
        return value
    }

    private func isSeparator(_ offset: Int) -> Bool {
        guard characters.indices.contains(offset) else { return false }
        return characters[offset] == "." || (characters[offset] == "," && !commaSeparatesValues)
    }

    /// Turns 1.000,5 or 1,000.5 into 1000.5. A single separator marks the decimals, unless the user
    /// writes the thousands that way and the digits fit.
    private func plainDigits(_ text: String) -> String? {
        let separators = text.filter { $0 == "." || $0 == "," }
        guard let last = separators.last else { return text }
        let isMixed = Set(separators).count > 1
        let fitsThousands = text.range(
            of: "^[1-9][0-9]{0,2}([.,][0-9]{3})+$", options: .regularExpression
        ) != nil
        if !isMixed, fitsThousands, separators.count > 1 || last != (decimalIsComma ? "," : ".") {
            return text.filter { $0 != last }
        }
        let parts = text.split(separator: last, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let whole = String(parts[0])
        if isMixed, whole.range(of: "^[1-9][0-9]{0,2}([.,][0-9]{3})+$", options: .regularExpression) == nil { return nil }
        return "0" + whole.filter { $0 != "." && $0 != "," } + "." + parts[1]
    }

    // MARK: Characters

    private var peek: Character? { index < characters.count ? characters[index] : nil }

    private mutating func skipSpaces() {
        while let next = peek, next.isWhitespace { index += 1 }
    }

    private mutating func take(_ marks: Set<Character>) -> Character? {
        skipSpaces()
        guard let next = peek, marks.contains(next) else { return nil }
        // Two stars are a power, not a multiplication.
        if next == "*", index + 1 < characters.count, characters[index + 1] == "*" { return nil }
        index += 1
        return next
    }

    private mutating func takePair(_ mark: Character) -> Bool {
        skipSpaces()
        guard index + 1 < characters.count, characters[index] == mark, characters[index + 1] == mark else { return false }
        index += 2
        return true
    }

    private mutating func takeLetters() -> String {
        let start = index
        while let next = peek, next.isLetter { index += 1 }
        return String(characters[start..<index])
    }

    private mutating func takeWord(_ words: Set<String>) -> Bool {
        let start = index
        skipSpaces()
        if words.contains(takeLetters()) { return true }
        index = start
        return false
    }
}
