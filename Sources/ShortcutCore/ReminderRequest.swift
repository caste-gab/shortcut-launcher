import Foundation

/// When to remember something, read from a note: chiamare Anna alle 18, domani alle 9 riunione, tra 20 minuti.
public struct ReminderRequest: Equatable, Sendable {
    public let date: Date
    /// The note without the words that say when.
    public let title: String
    /// False when the note says only the day, and the hour is a proposal.
    public let hasTime: Bool

    /// Nil when the note does not say when, or it is in the past. The words can be in English, Italian, or Spanish,
    /// whatever the language of the app: people write notes in their own.
    public init?(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        // Something that repeats, or that lasts, is not one moment.
        guard text.count <= 1_000, Self.first(\.repeating, in: text) == nil else { return nil }
        var rest = text
        var found: (date: Date, hasTime: Bool)?
        if let (_, match) = Self.first(\.interval, in: rest) {
            found = Self.date(after: match, now: now, calendar: calendar).map { ($0, true) }
            rest = match.removed(from: rest)
        } else {
            let time = Self.first(\.time, in: rest).flatMap { ClockTime($0.match) }
            if let time { rest = time.match.removed(from: rest) }
            let day = Self.first(\.day, in: rest)
            if let day { rest = day.match.removed(from: rest) }
            found = Self.date(day: day, time: time, now: now, calendar: calendar)
        }
        guard let found, found.date > now, found.date < now.addingTimeInterval(370 * 86_400) else { return nil }
        date = found.date
        hasTime = found.hasTime
        if let asking = Self.first(\.asking, in: rest) { rest = asking.match.removed(from: rest) }
        let title = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–"))
        self.title = title.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : title
    }

    private static func first(_ pattern: KeyPath<Words, NSRegularExpression>, in text: String) -> (words: Words, match: Match)? {
        Words.all.lazy.compactMap { words in Match(words[keyPath: pattern], in: text).map { (words, $0) } }.first
    }

    /// "tra 20 minuti": the days keep the hour, also when the clocks change.
    private static func date(after match: Match, now: Date, calendar: Calendar) -> Date? {
        guard let unit = match["unit"]?.lowercased() else { return nil }
        let amount = match["amount"].flatMap(Double.init) ?? (match["half"] == nil ? 1 : 0.5)
        let first = unit.folding(options: .diacriticInsensitive, locale: nil).prefix(1)
        switch first {
        case "m": return now.addingTimeInterval(amount * 60)
        case "o", "h": return now.addingTimeInterval(amount * 3_600)
        case "g", "d": return calendar.date(byAdding: .day, value: Int(amount), to: now)
        default: return calendar.date(byAdding: .day, value: Int(amount) * 7, to: now)
        }
    }

    private static func date(
        day found: (words: Words, match: Match)?, time: ClockTime?, now: Date, calendar: Calendar
    ) -> (date: Date, hasTime: Bool)? {
        let today = calendar.startOfDay(for: now)
        let name = found?.match["name"].map(Words.plain)
        let part = time?.part ?? found?.match["part"].flatMap(Words.part) ?? name.flatMap { found?.words.partOfToday[$0] }
        func moment(_ start: Date, _ hour: Int, _ minute: Int) -> Date? {
            hour == 24
                ? calendar.date(byAdding: .day, value: 1, to: start)
                : calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)
        }
        func adding(_ days: Int, to start: Date) -> Date? { calendar.date(byAdding: .day, value: days, to: start) }

        guard let (words, day) = found else {
            guard let time else { return nil }
            // Without a day it is the next time the clock says that hour.
            let hours = time.hours(part: part)
            let dates = hours.today.compactMap { moment(today, $0, time.minute) }
                + [adding(1, to: today).flatMap { moment($0, hours.usual, time.minute) }].compactMap { $0 }
            return dates.first { $0 > now }.map { ($0, true) }
        }
        let hour: Int
        if let time {
            hour = time.hours(part: part).usual
        } else {
            // "Oggi" alone says when something happened, more often than when it has to.
            guard name.flatMap({ words.days[$0] }) != 0 || part != nil else { return nil }
            hour = switch part { case .afternoon: 15; case .evening: 20; case .morning, nil: 9 }
        }
        let minute = time?.minute ?? 0
        let date: Date?
        if let offset = name.flatMap({ words.days[$0] }) {
            date = adding(offset, to: today).flatMap { moment($0, hour, minute) }
        } else if let weekday = day["weekday"].flatMap(words.weekday) {
            let days = (weekday - calendar.component(.weekday, from: now) + 7) % 7
            let next = adding(days, to: today).flatMap { moment($0, hour, minute) }
            date = next.flatMap { $0 > now ? $0 : adding(days + 7, to: today).flatMap { moment($0, hour, minute) } }
        } else if let number = (day["number"] ?? day["number2"]).flatMap({ Int($0) }),
                  let month = (day["month"] ?? day["month2"]).flatMap(words.month) {
            let year = calendar.component(.year, from: now)
            date = [year, year + 1].lazy.compactMap { year -> Date? in
                let parts = DateComponents(year: year, month: month, day: number)
                // The 31st of a month that has fewer days is not a date.
                guard let start = calendar.date(from: parts), calendar.component(.day, from: start) == number else { return nil }
                return moment(start, hour, minute)
            }.first { $0 > now }
        } else {
            date = nil
        }
        return date.map { ($0, time != nil) }
    }
}

private enum PartOfDay { case morning, afternoon, evening }

/// An hour as it was written, which may be of the morning or of the afternoon.
private struct ClockTime {
    let match: Match
    let hour: Int
    let minute: Int
    let part: PartOfDay?
    /// 18, 07:00, or 6 pm can be read in one way only.
    let isExact: Bool

    init?(_ match: Match) {
        self.match = match
        if match["noon"] != nil || match["midnight"] != nil {
            (hour, minute, part, isExact) = (match["noon"] == nil ? 24 : 12, 0, nil, true)
            return
        }
        let digits = match["hour"] ?? match["hour2"] ?? ""
        let written = Int(digits) ?? 1
        guard written <= 24 else { return nil }
        let half = (match["half"] ?? match["half2"]).map(Words.plain)
        if let half, ["am", "pm"].contains(half) {
            guard (1...12).contains(written) else { return nil }
            hour = written % 12 + (half == "pm" ? 12 : 0)
            isExact = true
        } else {
            hour = written
            isExact = written > 12 || written == 0 || digits.hasPrefix("0")
        }
        part = isExact ? nil : match["part"].flatMap(Words.part)
        minute = (match["minute"] ?? match["minute2"]).flatMap { Int($0) } ?? (match["and"].map { Words.plain($0).contains("quart") || Words.plain($0).contains("cuart") ? 15 : 30 } ?? 0)
    }

    /// The hours of the day it can mean today, in order, and the one it usually means on another day.
    func hours(part: PartOfDay?) -> (today: [Int], usual: Int) {
        guard !isExact else { return ([hour], hour) }
        switch part {
        case .morning: return ([hour], hour)
        case .afternoon, .evening: return ([hour % 12 + 12], hour % 12 + 12)
        case nil:
            guard hour < 12 else { return ([hour], hour) }
            return ([hour, hour + 12], hour < 6 ? hour + 12 : hour)
        }
    }
}

/// The first place where a pattern is found.
private struct Match {
    private let text: NSString
    private let result: NSTextCheckingResult

    init?(_ regex: NSRegularExpression, in text: String) {
        let string = text as NSString
        guard let result = regex.firstMatch(in: text, range: NSRange(location: 0, length: string.length)) else { return nil }
        self.text = string
        self.result = result
    }

    /// Nil also when the pattern has no such part.
    subscript(name: String) -> String? {
        guard result.regularExpression?.pattern.contains("(?<\(name)>") == true else { return nil }
        let range = result.range(withName: name)
        return range.location == NSNotFound ? nil : text.substring(with: range)
    }

    func removed(from text: String) -> String {
        (text as NSString).replacingCharacters(in: result.range, with: " ")
    }
}

/// How each language says when.
private struct Words: Sendable {
    let repeating: NSRegularExpression
    let asking: NSRegularExpression
    let interval: NSRegularExpression
    let time: NSRegularExpression
    let day: NSRegularExpression
    /// Today, tomorrow, and the others, with how many days they are from now.
    let days: [String: Int]
    let partOfToday: [String: PartOfDay]
    private let weekdays: [String]
    private let months: [[String]]

    /// `beforeDay` and `afterDay` are around the day, such as "il" in "il 5 gennaio".
    private init(
        locale: String, repeating: String, asking: String, interval: String, time: String,
        days: [String: Int], partOfToday: [String: PartOfDay], beforeDay: String, afterDay: String
    ) {
        // The patterns are written below: a wrong one is found by the first check.
        func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }
        self.repeating = regex(repeating)
        self.asking = regex(asking)
        self.interval = regex(interval)
        self.time = regex(time)
        self.days = days
        self.partOfToday = partOfToday
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: locale)
        weekdays = calendar.weekdaySymbols.map(Self.plain)
        months = [calendar.monthSymbols, calendar.shortMonthSymbols].map { $0.map(Self.plain) }
        // In Italian "2 set" is more often two sets than a day of September.
        let monthNames = Self.names(calendar.monthSymbols + calendar.shortMonthSymbols.filter { Self.plain($0) != "set" })
        let special = days.keys.sorted { $0.count > $1.count }.map {
            $0.replacingOccurrences(of: "manana", with: "ma[ñn]ana").replacingOccurrences(of: " ", with: #"\s+"#)
        }.joined(separator: "|")
        day = regex(
            #"\b(?:\#(beforeDay)\s+)?(?:(?<name>\#(special))|(?<weekday>\#(Self.names(calendar.weekdaySymbols)))|"#
                + #"(?<number>\d{1,2})(?:st|nd|rd|th|°|º)?\s+(?:de\s+|of\s+)?(?<month>\#(monthNames))|(?<month2>\#(monthNames))\s+(?<number2>\d{1,2})(?:st|nd|rd|th)?)\b"#
                + #"(?:\s+(?<part>\#(afterDay))\b)?"#
        )
    }

    static func plain(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0 != "." }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func part(_ text: String) -> PartOfDay? {
        let text = plain(text)
        if ["mattin", "manana", "morning"].contains(where: text.contains) { return .morning }
        if ["pomeriggio", "tarde", "afternoon"].contains(where: text.contains) { return .afternoon }
        return .evening
    }

    /// The names that macOS uses, also written without their accents.
    private static func names(_ symbols: [String]) -> String {
        symbols
            .map { $0.replacingOccurrences(of: ".", with: "") }
            .sorted { $0.count > $1.count }
            .map { $0.replacingOccurrences(of: "ì", with: "[ìi]").replacingOccurrences(of: "á", with: "[áa]").replacingOccurrences(of: "é", with: "[ée]") }
            .joined(separator: "|")
    }

    func weekday(_ name: String) -> Int? {
        weekdays.firstIndex(of: Self.plain(name)).map { $0 + 1 }
    }

    func month(_ name: String) -> Int? {
        months.lazy.compactMap { $0.firstIndex(of: Self.plain(name)) }.first.map { $0 + 1 }
    }

    static let all = [
        Words(
            locale: "it",
            repeating: #"\b(?:ogni|tutt[ie] (?:i|le)|dalle\s+\d{1,2}\S*\s+alle)\b"#,
            asking: #"^\s*(?:ricordami|ricorda|ricordarsi|ricordare)\s+(?:di\s+)?"#,
            interval: #"\b(?:tra|fra)\s+(?:(?<amount>\d{1,3})\s*|(?<half>mezz)['’]\s*|una?\s+|un['’]\s*)(?<unit>minut[oi]|min|or[ae]|h|giorn[oi]|settiman[ae])\b"#,
            time: #"\b(?:all[e]\s+(?:ore\s+)?(?<hour>\d{1,2})(?![\d%])(?:[:.](?<minute>[0-5]\d)(?!\d))?(?![:.]\d)|all['’]\s*(?<hour2>una))(?:\s+(?<and>e\s+mezz[ao]|e\s+(?:un\s+)?quarto))?(?:\s+(?<part>di\s+mattina|del\s+mattino|del\s+pomeriggio|di\s+sera|di\s+notte))?\b|\ba\s+(?:(?<noon>mezzogiorno)|(?<midnight>mezzanotte))\b"#,
            days: ["oggi": 0, "stasera": 0, "stamattina": 0, "domani": 1, "domattina": 1, "dopodomani": 2],
            partOfToday: ["stasera": .evening, "stamattina": .morning, "domattina": .morning],
            beforeDay: "(?:il|per)", afterDay: "mattina|pomeriggio|sera"
        ),
        Words(
            locale: "en",
            repeating: #"\b(?:every|each|from\s+\d{1,2}\S*\s+(?:to|until))\b"#,
            asking: #"^\s*(?:remind\s+me|remember)\s+(?:to\s+)?"#,
            interval: #"\bin\s+(?:(?<amount>\d{1,3})\s*|(?<half>half)\s+an?\s+|an?\s+|one\s+)(?<unit>minutes?|mins?|hours?|h|days?|weeks?)\b"#,
            time: #"\bat\s+(?<hour>\d{1,2})(?![\d%])(?::(?<minute>[0-5]\d)(?!\d))?(?!:\d)(?:\s*(?<half>[ap]\.?m\b\.?))?|\b(?<hour2>\d{1,2})(?::(?<minute2>[0-5]\d))?\s*(?<half2>[ap]\.?m\b\.?)|\bat\s+(?:(?<noon>noon)|(?<midnight>midnight))\b"#,
            days: ["today": 0, "tonight": 0, "tomorrow": 1],
            partOfToday: ["tonight": .evening],
            beforeDay: "(?:on|for)", afterDay: "morning|afternoon|evening|night"
        ),
        Words(
            locale: "es",
            repeating: #"\b(?:cada|todos\s+los|todas\s+las|de\s+\d{1,2}\S*\s+a\s+\d|desde\s+las)\b"#,
            asking: #"^\s*(?:recu[ée]rdame|recordar|acordarse\s+de)\s+(?:que\s+|de\s+)?"#,
            interval: #"\b(?:en|dentro\s+de)\s+(?:(?<amount>\d{1,3})\s*|(?<half>media)\s+|una?\s+)(?<unit>minutos?|min|horas?|h|d[ií]as?|semanas?)\b"#,
            time: #"\ba\s+las?\s+(?<hour>\d{1,2}|una)(?![\d%])(?:[:.](?<minute>[0-5]\d)(?!\d))?(?![:.]\d)(?:\s+(?<and>y\s+media|y\s+cuarto))?(?:\s+(?<part>de\s+la\s+(?:ma[ñn]ana|tarde|noche)))?\b|\b(?:al?|a\s+la)\s+(?:(?<noon>mediod[ií]a)|(?<midnight>medianoche))\b"#,
            days: ["hoy": 0, "esta noche": 0, "manana": 1, "pasado manana": 2],
            partOfToday: ["esta noche": .evening],
            beforeDay: "(?:el|para)", afterDay: #"por\s+la\s+(?:ma[ñn]ana|tarde|noche)"#
        )
    ]
}
