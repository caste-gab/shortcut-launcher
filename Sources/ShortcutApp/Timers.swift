import AppKit
import ShortcutCore

/// A timer, or a reminder: a timer about a note, which rings at an hour instead of after a while. One that keeps
/// the Mac awake counts down like the others, and does not ring.
struct RunningTimer: Codable, Equatable, Identifiable {
    var id = UUID()
    let name: String
    let duration: TimeInterval
    let end: Date
    /// The file of the note, for a reminder.
    var note: String?
    /// Nil in the timers saved by version 0.10.0 and earlier.
    var keepsAwake: Bool?

    var isAwake: Bool { keepsAwake == true }
    var title: String { isAwake ? tr("Mac sveglio") : name.isEmpty ? tr("Timer") : name }

    func remaining(at date: Date) -> TimeInterval {
        max(0, end.timeIntervalSince(date))
    }

    /// From 1, when it starts, to 0.
    func fractionLeft(at date: Date) -> Double {
        min(1, remaining(at: date) / duration)
    }
}

extension [RunningTimer] {
    /// The timers without the reminders: the user looks at them while they count.
    var countdowns: [RunningTimer] { filter { $0.note == nil } }

    /// The one that keeps the Mac awake.
    var awake: RunningTimer? { first(where: \.isAwake) }

    /// When each note has a reminder.
    var reminders: [String: Date] {
        reduce(into: [:]) { dates, timer in timer.note.map { dates[$0] = timer.end } }
    }

    /// When to look at them again. The seconds are only for who counts: a reminder can be days away, and is
    /// looked at now and then because the time spent asleep does not move a clock of the system.
    func nextBeat(after date: Date) -> Date? {
        let count = countdowns.first.map { timer -> TimeInterval in
            let remaining = timer.remaining(at: date)
            return remaining - remaining.rounded(.down)
        }
        let reminder = first { $0.note != nil }.map { Swift.min(30, $0.remaining(at: date)) }
        return [count, reminder].compactMap { $0 }.min().map { date.addingTimeInterval($0 + 0.01) }
    }
}

/// The timers of the user. They are saved until they ring, so closing or updating the app does not lose them.
@MainActor
final class TimerCenter: ObservableObject {
    private static let key = "timers"
    static let snooze: TimeInterval = 10 * 60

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
    private var awakeActivity: NSObjectProtocol?

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        timers = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([RunningTimer].self, from: $0) } ?? []
        startClock()
    }

    func start(duration: TimeInterval, name: String) {
        add(RunningTimer(name: name, duration: duration, end: now().addingTimeInterval(duration)))
    }

    /// In place of the time chosen before.
    func keepAwake(for duration: TimeInterval) {
        let timer = RunningTimer(name: "", duration: duration, end: now().addingTimeInterval(duration), keepsAwake: true)
        add(timer, to: timers.filter { !$0.isAwake })
    }

    /// In place of the reminder the note already had.
    func remind(_ name: String, at date: Date, note: String) {
        let others = timers.filter { $0.note != note }
        add(RunningTimer(name: name, duration: date.timeIntervalSince(now()), end: date, note: note), to: others)
    }

    /// Rings again: a timer after its whole duration, a reminder in a few minutes.
    func again(_ timer: RunningTimer) {
        if let note = timer.note {
            remind(timer.name, at: now().addingTimeInterval(Self.snooze), note: note)
        } else {
            start(duration: timer.duration, name: timer.name)
        }
    }

    /// Removes the reminder of a note, and gives it back for when the note returns.
    @discardableResult
    func takeReminder(of note: String) -> RunningTimer? {
        let reminder = timers.first { $0.note == note }
        if let reminder { remove(reminder.id) }
        return reminder
    }

    func putBack(_ reminder: RunningTimer) {
        if reminder.end > now() { add(reminder, to: timers.filter { $0.note != reminder.note }) }
    }

    private func add(_ timer: RunningTimer, to others: [RunningTimer]? = nil) {
        change(to: ((others ?? timers) + [timer]).sorted { $0.end < $1.end })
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
        let ringing = ended.filter { !$0.isAwake }
        if !ringing.isEmpty { onRing(ringing) }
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

    /// Asks macOS not to turn off the screen and not to sleep when nobody touches the Mac. macOS forgets it by itself
    /// if the app quits.
    private func holdAwake() {
        let isNeeded = timers.awake.map { $0.end > now() } == true
        if isNeeded, awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Shortcut Launcher keeps the Mac awake"
            )
        } else if !isNeeded, let awakeActivity {
            ProcessInfo.processInfo.endActivity(awakeActivity)
            self.awakeActivity = nil
        }
    }

    /// One clock for every timer.
    private func startClock() {
        holdAwake()
        clock?.invalidate()
        clock = nil
        guard let next = timers.nextBeat(after: now()) else {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            return
        }
        if activity == nil {
            // Without this macOS slows down an app that has no window in front, and the timer rings late.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "timers")
        }
        let clock = Timer(fire: Date(timeIntervalSinceNow: next.timeIntervalSince(now())), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.ringDue()
                self?.onTick()
                self?.startClock()
            }
        }
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }
}
