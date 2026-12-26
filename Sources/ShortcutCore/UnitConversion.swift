import Foundation

/// The result of a conversion written as text, such as 10 km in miglia, 70 kg to pounds, or 30 c en f.
public struct UnitConversion: Equatable, Sendable {
    public let value: Double
    private let unit: MeasureUnit

    /// The words between the two units, in English, Italian, and Spanish.
    private static let connectors: Set<String> = ["in", "a", "to", "into", "as", "en"]
    private static let units = Dictionary(
        MeasureUnit.all.flatMap { unit in Set(unit.names).map { ($0, [unit]) } }, uniquingKeysWith: +
    )

    /// Nil when the text is not an amount with its unit, followed by another unit of the same kind.
    public init?(_ text: String, locale: Locale = .current) {
        guard text.count <= 200 else { return nil }
        let plain = Self.plain(text)
        let start = plain.prefix { $0.isNumber || " .,()+-*/^".contains($0) }
        guard let end = start.lastIndex(where: { $0.isNumber || $0 == ")" }) else { return nil }
        // The brackets and the multiplication make a calculation also of a number alone.
        guard let amount = Calculation("(\(plain[...end]))*1", locale: locale)?.value else { return nil }

        // In "5 in in cm" the first "in" is a unit.
        let words = plain[plain.index(after: end)...].split(separator: " ")
        for index in words.indices.dropFirst().dropLast() where Self.connectors.contains(String(words[index])) {
            let sources = Self.units[words[..<index].joined(separator: " ")] ?? []
            let targets = Self.units[words[(index + 1)...].joined(separator: " ")] ?? []
            for source in sources {
                guard let target = targets.first(where: { $0.kind == source.kind }) else { continue }
                let base = amount * source.factor + source.offset
                value = source == target ? amount : (base - target.offset) / target.factor
                unit = target
                guard value.isFinite else { return nil }
                return
            }
        }
        return nil
    }

    public func formatted(locale: Locale = .current) -> String {
        "\(number(locale: locale, grouping: true)) \(symbol)"
    }

    /// The number alone, without the separators of the thousands, which other apps may not understand.
    public func copied(locale: Locale = .current) -> String {
        number(locale: locale, grouping: false)
    }

    /// The names that would leave a doubt between two units.
    public static var ambiguousNames: [String] {
        units.filter { Set($0.value.map(\.kind)).count < $0.value.count }.map(\.key).sorted()
    }

    private static func plain(_ text: String) -> String {
        var plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        for (written, read) in [
            ("²", "2"), ("³", "3"), ("^2", "2"), ("^3", "3"), ("’", "'"), ("−", "-"), ("->", " in "), ("→", " in "), ("=", " in ")
        ] { plain = plain.replacingOccurrences(of: written, with: read) }
        return plain
    }

    private var symbol: String {
        let isOne = value == 1
        return switch unit.symbol {
        case "day": isOne ? tr("giorno") : tr("giorni")
        case "week": isOne ? tr("settimana") : tr("settimane")
        case "year": isOne ? tr("anno") : tr("anni")
        default: unit.symbol
        }
    }

    private func number(locale: Locale, grouping: Bool) -> String {
        let size = abs(value)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.usesGroupingSeparator = grouping
        formatter.numberStyle = size != 0 && (size >= 1e15 || size < 1e-9) ? .scientific : .decimal
        if size != 0, size < 1 || size >= 1e15 {
            formatter.usesSignificantDigits = true
            formatter.maximumSignificantDigits = 5
        } else {
            formatter.maximumFractionDigits = 4
        }
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? String(value)
    }
}
