import AppKit
import ShortcutCore

struct RunningTimer: Codable, Equatable, Identifiable {
    var id = UUID()
    let name: String
    let duration: TimeInterval
    let end: Date

    var title: String { name.isEmpty ? tr("Timer") : name }

    func remaining(at date: Date) -> TimeInterval {
        max(0, end.timeIntervalSince(date))
    }

    /// From 1, when it starts, to 0.
    func fractionLeft(at date: Date) -> Double {
        min(1, remaining(at: date) / duration)
    }
}

/// The timers of the user. They are saved until they ring, so closing or updating the app does not lose them.
@MainActor
final class TimerCenter: ObservableObject {
    private static let key = "timers"

    /// The first to ring is the first.
    @Published private(set) var timers: [RunningTimer]
    /// Called once with the timers that have just ended.
    var onRing: ([RunningTimer]) -> Void = { _ in }
    /// Called every second while there is a timer, and when the last one goes away.
    var onTick: () -> Void = {}

    private let defaults: UserDefaults
    private let now: () -> Date
    private var clock: Timer?
    private var activity: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        timers = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([RunningTimer].self, from: $0) } ?? []
        startClock()
    }

    func start(duration: TimeInterval, name: String) {
        let timer = RunningTimer(name: name, duration: duration, end: now().addingTimeInterval(duration))
        change(to: (timers + [timer]).sorted { $0.end < $1.end })
    }

    func remove(_ id: UUID) {
        change(to: timers.filter { $0.id != id })
    }

    /// Compares with the time of day, so a timer that ended while the Mac was asleep rings when it wakes.
    func ringDue() {
        let date = now()
        let ended = timers.filter { $0.end <= date }
        guard !ended.isEmpty else { return }
        change(to: timers.filter { $0.end > date })
        onRing(ended)
    }

    private func change(to timers: [RunningTimer]) {
        self.timers = timers
        if timers.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(try? JSONEncoder().encode(timers), forKey: Self.key)
        }
        startClock()
        onTick()
    }

    /// One clock for every timer. It beats when the seconds of the next one change, so that one rings on time.
    private func startClock() {
        clock?.invalidate()
        clock = nil
        guard let next = timers.first else {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            return
        }
        if activity == nil {
            // Without this macOS slows down an app that has no window in front, and the timer rings late.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "timers")
        }
        let remaining = next.remaining(at: now())
        let clock = Timer(
            fire: Date(timeIntervalSinceNow: remaining - remaining.rounded(.down) + 0.01), interval: 1, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.ringDue()
                self?.onTick()
            }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }
}
