import Foundation

/// A timer written as text, such as timer 10 min pasta, timer 1h30, or timer 5:30. Also how long to keep the Mac
/// awake, such as awake 2 hours.
public struct TimerRequest: Equatable, Sendable {
    /// Seconds. Nil when the text has no duration, or one that makes no sense.
    public let duration: TimeInterval?
    public let name: String
    public let keepsAwake: Bool

    private static let keywords: Set<String> = ["timer", "temporizador"]
    private static let awakeKeywords: Set<String> = ["sveglio", "awake", "despierto"]
    private static let longest: TimeInterval = 100 * 3600
    private static let units: [String: TimeInterval] = [
        3600: ["h", "hr", "hrs", "ora", "ore", "hour", "hours", "hora", "horas"],
        60: ["m", "min", "mins", "minuto", "minuti", "minute", "minutes", "minutos"],
        1: ["s", "sec", "secs", "secondo", "secondi", "second", "seconds", "segundo", "segundos"]
    ].reduce(into: [:]) { units, pair in pair.value.forEach { units[$0] = TimeInterval(pair.key) } }
    /// Small words around a duration, which are not part of the name.
    private static let links: Set<String> = ["di", "da", "per", "e", "for", "of", "and", "de", "para", "por", "y"]

    /// Nil when the text does not start with the word for one of them, in English, Italian, or Spanish.
    public init?(_ text: String) {
        guard text.count <= 200 else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first.map(Self.plain) else { return nil }
        keepsAwake = Self.awakeKeywords.contains(first)
        guard keepsAwake || Self.keywords.contains(first) else { return nil }

        var rest = Array(words.dropFirst())
        var found: TimeInterval?
        for start in rest.indices {
            guard let (seconds, count) = Self.duration(in: rest[start...]) else { continue }
            found = seconds
            rest.removeSubrange(start..<start + count)
            break
        }
        if found == nil, let index = rest.firstIndex(where: { Self.number($0) != nil }), let minutes = Self.number(rest[index]) {
            found = minutes * 60
            rest.remove(at: index)
        }
        duration = found.flatMap { $0 >= 1 && $0 <= Self.longest ? $0.rounded() : nil }
        while let word = rest.first, Self.links.contains(Self.plain(word)) { rest.removeFirst() }
        while let word = rest.last, Self.links.contains(Self.plain(word)) { rest.removeLast() }
        name = rest.joined(separator: " ")
        // It has no name: with other words it is an ordinary search.
        if keepsAwake, !name.isEmpty { return nil }
    }

    /// A duration in a few characters that are the same in every language: 1 h 30 min.
    public static func written(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        return [(seconds / 3600, "h"), (seconds / 60 % 60, "min"), (seconds % 60, "s")]
            .filter { $0.0 > 0 }
            .map { "\($0.0) \($0.1)" }
            .joined(separator: " ")
    }

    /// The time left, as on a clock: 9:58.
    public static func countdown(_ remaining: TimeInterval) -> String {
        // A second that has begun still counts, so the clock says 0:00 only when it rings.
        let seconds = max(0, Int(remaining.rounded(.up)))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        let tail = String(format: "%02d", seconds % 60)
        return hours > 0 ? "\(hours):\(String(format: "%02d", minutes)):\(tail)" : "\(minutes):\(tail)"
    }

    /// The duration at the start of these words, and how many of them it takes.
    private static func duration(in words: ArraySlice<String>) -> (TimeInterval, Int)? {
        if let clock = words.first.flatMap(clock) { return (clock, 1) }
        var total: TimeInterval = 0
        var used = 0
        while true {
            // "1 ora e 30 minuti": a small word can join two parts.
            let joins = used > 0 && words.dropFirst(used).first.map { links.contains(plain($0)) } == true
            let left = words.dropFirst(used + (joins ? 1 : 0))
            guard let word = left.first else { break }
            if let seconds = joined(plain(word)) {
                total += seconds
                used += 1 + (joins ? 1 : 0)
            } else if let amount = number(word), let unit = left.dropFirst().first.flatMap({ units[plain($0)] }) {
                total += amount * unit
                used += 2 + (joins ? 1 : 0)
            } else {
                break
            }
        }
        return used == 0 ? nil : (total, used)
    }

    /// 5:30 or 1:05:00.
    private static func clock(_ word: String) -> TimeInterval? {
        let parts = word.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), let first = Int(parts[0]), first >= 0, parts[0].count <= 3 else { return nil }
        let others = parts.dropFirst().compactMap { $0.count == 2 ? Int($0) : nil }
        guard others.count == parts.count - 1, others.allSatisfy({ (0..<60).contains($0) }) else { return nil }
        return TimeInterval(others.reduce(first) { $0 * 60 + $1 })
    }

    /// 10min, 1h30m, or 1h30, where the last number is minutes.
    private static func joined(_ word: String) -> TimeInterval? {
        var rest = word[...]
        var total: TimeInterval = 0
        var lastUnit: TimeInterval?
        while !rest.isEmpty {
            let digits = rest.prefix { $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }
            guard let amount = number(String(digits)) else { return nil }
            rest = rest.dropFirst(digits.count)
            let letters = rest.prefix(while: \.isLetter)
            rest = rest.dropFirst(letters.count)
            if letters.isEmpty {
                guard rest.isEmpty, lastUnit == 3600 else { return nil }
                return total + amount * 60
            }
            guard let unit = units[String(letters)] else { return nil }
            total += amount * unit
            lastUnit = unit
        }
        return lastUnit == nil ? nil : total
    }

    private static func number(_ word: String) -> Double? {
        guard word.count <= 7, word.first?.isNumber == true, word.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }) else {
            return nil
        }
        return Double(word.replacingOccurrences(of: ",", with: "."))
    }

    private static func plain(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
