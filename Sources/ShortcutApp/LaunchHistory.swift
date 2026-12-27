import Foundation

/// How much the user opens each app and shortcut from the search, to list first what they use most. It stays on
/// this Mac, and fades: a month later a time counts half, and what is not opened any more is forgotten.
@MainActor
final class LaunchHistory {
    private struct Entry: Codable {
        var times: Double
        var date: Date

        func times(at now: Date) -> Double {
            times * pow(0.5, max(0, now.timeIntervalSince(date)) / LaunchHistory.halfLife)
        }
    }

    static let key = "launchHistory"
    private nonisolated static let halfLife: TimeInterval = 30 * 86_400
    /// About six months after the last time, for something opened once.
    private static let least = 0.015

    private let defaults: UserDefaults
    private let now: () -> Date
    private var entries: [String: Entry]

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        entries = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// The larger, the more it is used.
    func scores() -> [String: Double] {
        let date = now()
        return entries.mapValues { $0.times(at: date) }
    }

    func add(_ id: String) {
        let date = now()
        entries[id] = Entry(times: (entries[id]?.times(at: date) ?? 0) + 1, date: date)
        entries = entries.filter { $0.value.times(at: date) >= Self.least }
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
