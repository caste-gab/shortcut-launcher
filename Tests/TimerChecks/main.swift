import AppKit
import ShortcutCore
import SwiftUI

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

/// What was understood, as "seconds|name", "?|name" without a duration, or "-" when it is not about timers.
func read(_ text: String) -> String {
    guard let request = TimerRequest(text) else { return "-" }
    return "\(request.duration.map { String(Int($0)) } ?? "?")|\(request.name)"
}

func expect(_ pairs: [(String, String)], _ message: String) {
    let wrong = pairs.filter { read($0.0) != $0.1 }.map { "\($0.0) = \(read($0.0)), not \($0.1)" }
    check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
}

func checkRequests() {
    expect([
        ("timer 10 min", "600|"), ("timer 10", "600|"), ("timer 10min", "600|"), ("timer 10 minuti", "600|"), ("TIMER 10 Minutes", "600|"),
        ("timer 90 s", "90|"), ("timer 45 secondi", "45|"), ("timer 2 ore", "7200|"), ("timer 1,5 h", "5400|"), ("timer 1.5 hours", "5400|"),
        ("temporizador 3 horas", "10800|"), ("timer 1 minuto", "60|")
    ], "a duration is a number with its unit, or minutes without one")
    expect([
        ("timer 1h30", "5400|"), ("timer 1h30m", "5400|"), ("timer 1h 30min", "5400|"), ("timer 1 ora e 30 minuti", "5400|"), ("timer 1 hour and 5 minutes", "3900|"),
        ("timer 2 min 30 s", "150|"), ("timer 5:30", "330|"), ("timer 1:05:00", "3900|"), ("timer 0:45", "45|")
    ], "hours, minutes, and seconds can be together, also as on a clock")
    expect([
        ("timer 10 min pasta", "600|pasta"), ("timer pasta 10 min", "600|pasta"), ("timer di 10 minuti per la pasta", "600|la pasta"), ("timer 8 Tè verde", "480|Tè verde"),
        ("timer for 10 min for Tea", "600|Tea"), ("timer 1h30 forno 2", "5400|forno 2"), ("timer 10 min riunione alle 15", "600|riunione alle 15")
    ], "the rest is the name, as it was written")
    expect([
        ("timer", "?|"), (" timer ", "?|"), ("timer pasta", "?|pasta"), ("timer 0", "?|"), ("timer 0 min pasta", "?|pasta"), ("timer iphone15", "?|iphone15"), ("timer 500 h", "?|")
    ], "without a duration that makes sense there is only a name")
    expect([("time 10", "-"), ("timers", "-"), ("il timer 10", "-"), ("", "-"), ("10 min", "-"), ("timer10", "-")], "other searches are left alone")
    check(TimerRequest("timer " + String(repeating: "9", count: 100_000)) == nil, "a very long text is refused")
    let written = [45, 60, 90, 600, 5400, 3600, 3661].map { TimerRequest.written($0) }
    check(written == ["45 s", "1 min", "1 min 30 s", "10 min", "1 h 30 min", "1 h", "1 h 1 min 1 s"], "a duration is written in a short way \(written)")
    let left = [0, 9, 65, 599.2, 3600, 36_005].map { TimerRequest.countdown($0) }
    check(left == ["0:00", "0:09", "1:05", "10:00", "1:00:00", "10:00:05"], "the time left counts down to the second \(left)")
}

func checkAwakeRequests() {
    func read(_ text: String) -> String {
        guard let request = TimerRequest(text), request.keepsAwake else { return "-" }
        return request.duration.map { String(Int($0)) } ?? "?"
    }
    let pairs = [
        ("sveglio 2 ore", "7200"), ("Sveglio 2h", "7200"), ("sveglio 90 min", "5400"), ("sveglio per 1 ora e 30 minuti", "5400"), ("sveglio 1:30:00", "5400"),
        ("awake 2 hours", "7200"), ("awake for 45 min", "2700"), ("despierto 3 horas", "10800"), ("sveglio", "?"), ("sveglio 0", "?"), ("sveglio 500 h", "?"),
        ("sveglio presto", "-"), ("sveglio 2 ore presto", "-"), ("awake lyrics", "-"), ("sveglia 7", "-"), ("sempre sveglio", "-"), ("timer 2 ore", "-")
    ]
    let wrong = pairs.filter { read($0.0) != $0.1 }.map { "\($0.0) = \(read($0.0)), not \($0.1)" }
    check(wrong.isEmpty, (["keeping the Mac awake is asked in three languages, and other searches are left alone"] + wrong).joined(separator: "\n  "))
    check(TimerRequest("timer 10 min")?.keepsAwake == false, "a timer does not keep the Mac awake")
}

/// What macOS says that this program is holding.
func assertions() -> String {
    let process = Process(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["-g", "assertions"]
    process.standardOutput = output
    try! process.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return text.split(separator: "\n").filter { $0.contains("pid \(getpid())(") }.joined(separator: "\n")
}

@MainActor
func checkAwake() {
    let suite = "TimerChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var now = Date()
    var rung: [String] = []
    let center = TimerCenter(defaults: defaults, now: { now })
    center.onRing = { rung += $0.map(\.name) }
    func holds() -> Bool { ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep"].allSatisfy(assertions().contains) }
    center.start(duration: 60, name: "tè")
    check(!holds(), "a timer lets the Mac sleep")
    center.keepAwake(for: 7_200)
    check(holds(), "macOS says that the Mac and its screen are kept awake")
    check(center.timers.countdowns.map(\.title) == ["tè", "Mac sveglio"] && center.timers.awake?.remaining(at: now) == 7_200, "it counts down with the timers")
    center.keepAwake(for: 3_600)
    check(center.timers.countdowns.count == 2 && center.timers.awake?.duration == 3_600, "a new time takes the place of the one before")
    let reopened = TimerCenter(defaults: defaults, now: { now })
    check(reopened.timers == center.timers, "it goes on when the app opens again")
    reopened.remove(reopened.timers.awake!.id)
    center.remove(center.timers.awake!.id)
    check(!holds() && center.timers.map(\.name) == ["tè"], "removing it lets the Mac sleep again")
    center.keepAwake(for: 30)
    now += 31
    center.ringDue()
    check(!holds() && rung.isEmpty && center.timers.awake == nil, "at the end it stops by itself, without ringing")
    now += 60
    center.ringDue()
    check(rung == ["tè"], "while the timers go on ringing")
    center.keepAwake(for: 30)
    now += 31
    let late = TimerCenter(defaults: defaults, now: { now })
    late.ringDue()
    center.ringDue()
    check(!holds() && late.timers.isEmpty, "one that ended while the app was closed leaves nothing behind")
}

@MainActor
func checkCenter() {
    let suite = "TimerChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var rung: [String] = []
    let center = TimerCenter(defaults: defaults, now: { now })
    center.onRing = { rung += $0.map(\.name) }
    center.start(duration: 600, name: "pasta")
    center.start(duration: 60, name: "tè")
    center.start(duration: 3600, name: "")
    check(center.timers.map(\.name) == ["tè", "pasta", ""] && center.timers[2].title == "Timer", "the first to ring is the first in the list")
    check(center.timers[1].remaining(at: now) == 600, "a timer knows the time left")
    let half = center.timers[1]
    check(half.fractionLeft(at: now) == 1 && half.fractionLeft(at: now + 300) == 0.5 && half.fractionLeft(at: now + 900) == 0, "the ring of a timer empties with it")
    now += 59
    center.ringDue()
    check(rung.isEmpty && center.timers.count == 3, "nothing rings before its time")
    now += 1
    center.ringDue()
    check(rung == ["tè"] && center.timers.map(\.name) == ["pasta", ""], "a timer rings once and leaves the list")
    center.remove(center.timers[0].id)
    now += 1000
    center.ringDue()
    check(rung == ["tè"] && center.timers.count == 1, "a removed timer never rings")

    let reopened = TimerCenter(defaults: defaults, now: { now })
    check(reopened.timers == center.timers, "the timers are still there after the app opens again")
    now += 100_000
    let late = TimerCenter(defaults: defaults, now: { now })
    var missed = 0
    late.onRing = { missed += $0.count }
    late.ringDue()
    check(missed == 1 && late.timers.isEmpty && TimerCenter(defaults: defaults, now: { now }).timers.isEmpty, "one that ended while the app was closed rings at the next launch, once")

    let real = TimerCenter(defaults: UserDefaults(suiteName: suite + "-real")!)
    defer { UserDefaults(suiteName: suite + "-real")!.removePersistentDomain(forName: suite + "-real") }
    var ended: Date?
    var ticks = 0
    real.onRing = { _ in ended = Date() }
    real.onTick = { ticks += 1 }
    let start = Date()
    real.start(duration: 2, name: "vero")
    RunLoop.main.run(until: start.addingTimeInterval(3))
    let delay = ended.map { $0.timeIntervalSince(start) - 2 } ?? 99
    check(delay >= 0 && delay < 0.3 && ticks >= 2, "a real timer rings on time, and the clock moves every second \(delay)")
}

@MainActor
func checkReminders() {
    let suite = "Reminders-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    // As version 0.7.0 saved a timer.
    let old = #"[{"id":"6D0C0F0E-0000-4000-8000-000000000001","name":"pasta","duration":600,"end":800000600}]"#
    defaults.set(Data(old.utf8), forKey: "timers")
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let center = TimerCenter(defaults: defaults, now: { now })
    var rung: [RunningTimer] = []
    center.onRing = { rung += $0 }
    check(center.timers.map(\.name) == ["pasta"] && center.timers[0].note == nil, "the timers of the old version are still there")

    center.remind("chiamare Anna", at: now + 3_600, note: "a.md")
    center.remind("dentista", at: now + 300, note: "b.md")
    check(center.timers.map(\.name) == ["dentista", "pasta", "chiamare Anna"] && center.timers.countdowns.map(\.name) == ["pasta"], "reminders wait with the timers, and are not among those that count down")
    check(center.timers.reminders == ["a.md": now + 3_600, "b.md": now + 300], "each is about its note")
    center.remind("chiamare Anna", at: now + 7_200, note: "a.md")
    check(center.timers.count == 3 && center.timers.reminders["a.md"] == now + 7_200, "a note has one reminder, the last")
    check(TimerCenter(defaults: defaults, now: { now }).timers == center.timers, "they are still there after the app opens again")

    let taken = center.takeReminder(of: "b.md")
    check(taken?.name == "dentista" && center.timers.reminders["b.md"] == nil && center.takeReminder(of: "b.md") == nil, "a removed note takes its reminder away")
    center.putBack(taken!)
    check(center.timers.reminders["b.md"] == now + 300, "and brings it back")
    now += 300
    center.ringDue()
    check(rung.map(\.name) == ["dentista"] && center.timers.reminders.count == 1, "a reminder rings once")
    center.putBack(taken!)
    check(center.timers.reminders["b.md"] == nil, "one that has passed does not come back")

    center.again(rung[0])
    check(center.timers.reminders["b.md"] == now + 600 && center.timers.first { $0.note == "b.md" }?.name == "dentista", "it can ring again ten minutes later")
    let timer = center.timers.countdowns[0]
    center.again(timer)
    check(center.timers.countdowns.last?.end == now + timer.duration, "while a timer starts again from its duration")
}

@MainActor
func checkRealReminder() {
    let suite = "RealReminder-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let center = TimerCenter(defaults: defaults)
    var rung: (name: String, date: Date)?
    center.onRing = { rung = ($0[0].name, Date()) }
    let date = Date() + 1.5
    center.remind("bere acqua", at: date, note: "a.md")
    RunLoop.main.run(until: date + 0.6)
    let delay = rung?.date.timeIntervalSince(date) ?? 99
    check(rung?.name == "bere acqua" && delay >= 0 && delay < 0.3 && center.timers.isEmpty, "a real reminder rings on time \(delay)")
}

@MainActor
func checkBeats() {
    let now = Date()
    func beat(_ timers: [RunningTimer]) -> TimeInterval? { timers.nextBeat(after: now).map { ($0.timeIntervalSince(now) * 100).rounded() / 100 } }
    let timer = RunningTimer(name: "", duration: 100, end: now + 99.4)
    func reminder(_ seconds: TimeInterval) -> RunningTimer { RunningTimer(name: "", duration: 9_000, end: now + seconds, note: "a.md") }
    check(beat([]) == nil && beat([timer]) == 0.41, "a timer beats when its seconds change")
    check(beat([reminder(8_000)]) == 30.01 && beat([reminder(12)]) == 12.01, "a reminder is looked at now and then, and rings on time")
    check(beat([reminder(8_000), timer]) == 0.41 && beat([reminder(0.2), timer]) == 0.21, "together, the first of the two")
}

@MainActor
func checkSounds() throws {
    let suite = "TimerSounds-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for name in ["Mia sveglia.wav", "Glass.aiff", "note.txt", ".nascosto.aiff"] { try Data().write(to: folder.appendingPathComponent(name)) }

    let system = TimerSound.all()
    check(system.count >= 10 && system.contains("Glass") && system == system.sorted() && system.allSatisfy { NSSound(named: $0) != nil }, "every sound in the list can be played \(system.count)")
    let own = TimerSound.all(in: [URL(fileURLWithPath: "/System/Library/Sounds"), folder])
    check(own.contains("Mia sveglia") && own.filter { $0 == "Glass" }.count == 1 && !own.contains("note") && !own.contains(".nascosto"), "the sounds the user added to the Mac are in the list too, once")
    check(TimerSound.value(from: defaults) == "Glass", "at first a timer sounds like a glass")
    defaults.set("Submarine", forKey: TimerSound.key)
    check(TimerSound.value(from: defaults) == "Submarine", "the chosen sound is remembered")
    defaults.set(TimerSound.silent, forKey: TimerSound.key)
    check(TimerSound.value(from: defaults) == TimerSound.silent && TimerSound.title(TimerSound.silent) == "Nessuna", "a timer can be silent")
    defaults.set("Sparito", forKey: TimerSound.key)
    check(TimerSound.value(from: defaults) == "Glass", "a sound that is not there any more gives way to the first one")
    check(TimerSound.interval(for: "Funk") > NSSound(named: "Funk")!.duration && TimerSound.interval(for: "Tink") == 1.5 && TimerSound.interval(for: "") == 1.5, "a sound ends before it starts again")
}

@MainActor
func checkSearch() {
    let now = Date()
    let pasta = RunningTimer(name: "pasta", duration: 600, end: now + 600)
    let tea = RunningTimer(name: "tè", duration: 60, end: now + 60)
    func model(_ timers: [RunningTimer], on: Bool = true) -> WebSearchModel {
        let model = WebSearchModel(engine: .google, applications: [], options: SearchOptions(calculates: true, startsTimers: on))
        model.timers = timers
        return model
    }
    func starts(_ model: WebSearchModel) -> [String] {
        model.results.compactMap { if case .startTimer(let duration, let name) = $0 { "\(Int(duration))|\(name)" } else { nil } }
    }
    let empty = model([])
    empty.query = "timer 10 min pasta"
    check(starts(empty) == ["600|pasta"] && empty.selection == 0 && empty.results.last?.id == "web", "Return starts the timer that was written")
    empty.query = "timer"
    check(starts(empty) == ["300|", "600|", "1500|"], "the word alone offers some durations")
    empty.query = "timer pasta"
    check(starts(empty) == ["300|pasta", "600|pasta", "1500|pasta"], "a name without a duration keeps the name")

    let busy = model([tea, pasta])
    busy.query = "timer"
    check(busy.results.prefix(2).map(\.id) == [SearchResult.timer(tea).id, SearchResult.timer(pasta).id], "the word alone lists the running timers first")
    busy.query = "timer 5"
    check(starts(busy) == ["300|"] && busy.selection == 0 && busy.results.contains(.timer(pasta)), "a new timer comes before the running ones")
    busy.query = "timer"
    busy.moveSelection(by: 1)
    busy.timers = [pasta]
    check(busy.selected == .timer(pasta), "when one rings, the chosen one stays chosen")
    busy.query = "past"
    check(!busy.results.contains(.timer(pasta)), "other searches do not show the timers")
    func awake(_ model: WebSearchModel) -> [Int] { model.results.compactMap { if case .keepAwake(let duration) = $0 { Int(duration) } else { nil } } }
    empty.query = "sveglio 2 ore"
    check(awake(empty) == [7_200] && empty.selection == 0 && starts(empty).isEmpty, "Return keeps the Mac awake for the time that was written")
    empty.query = "sveglio"
    check(awake(empty) == [1_800, 3_600, 7_200], "the word alone offers some times")
    let still = RunningTimer(name: "", duration: 7_200, end: now + 7_200, keepsAwake: true)
    let both = model([tea, still])
    both.query = "sveglio"
    check(both.results.first == .timer(still) && !both.results.contains(.timer(tea)), "and shows first the one that is running, without the timers")
    both.query = "timer"
    check(both.results.prefix(2).map(\.id) == [SearchResult.timer(tea).id, SearchResult.timer(still).id], "the timers show it with them")
    let guide = WebSearchModel(engine: .google, applications: [], options: SearchOptions(calculates: true, startsTimers: true, takesNotes: true, controlsMusic: true, findsFiles: true, keywords: SearchKeyword.starters))
    guide.query = "?"
    check(guide.results.contains { if case .guide(let item) = $0 { item.text == "sveglio " } else { false } } && CGFloat(guide.results.count) * WebSearchModel.rowHeight < guide.size.height, "the guide speaks of it, and has room for every row")
    let off = model([pasta], on: false)
    off.query = "sveglio 2 ore"
    check(off.results.map(\.id) == ["web"], "with the timers off this word too is ordinary text")
    off.query = "timer 10"
    check(off.results.map(\.id) == ["web"], "with the timers off the word is ordinary text")
}

/// Opens windows: run with --windows.
@MainActor
func checkAlert() {
    func panels() -> [NSPanel] { NSApplication.shared.windows.compactMap { $0 as? FloatingCapsulePanel }.filter(\.isVisible) }
    func settle(_ seconds: TimeInterval = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func click(_ x: CGFloat, _ y: CGFloat, in panel: NSPanel) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            )!)
        }
        settle()
    }
    var sounds = 0
    var again: [RunningTimer] = []
    let alert = TimerAlertCoordinator(size: { 1 }, sound: { "Tink" }, play: { _ in sounds += 1 }) { again.append($0) }
    let now = Date()
    let pasta = RunningTimer(name: "pasta", duration: 600, end: now)
    let tea = RunningTimer(name: "tè", duration: 60, end: now)
    alert.show([pasta])
    settle()
    guard let panel = panels().first else { fatalError("FAIL: the alert appears") }
    let area = (panel.screen ?? NSScreen.main!).visibleFrame
    let margin = TerminalCapsuleMetrics.shadowMargin
    let frame = panel.frame.insetBy(dx: margin, dy: margin)
    check(area.contains(frame) && abs(frame.midX - area.midX) < 1 && !panel.isKeyWindow, "the alert is at the top of the screen and leaves the keyboard where it is")
    settle(1.6)
    check(sounds == 2, "it goes on ringing until the user answers")
    alert.show([tea])
    settle()
    check(panels().count == 1 && panel.frame.height == 2 * TimerAlertModel.rowHeight + 2 * margin && panel.frame.maxY == frame.maxY + margin, "a second timer joins the same capsule")

    // The buttons are at the end of each row: Stop is the last.
    click(panel.frame.width - margin - 35, margin + TimerAlertModel.rowHeight / 2, in: panel)
    check(panel.isVisible && panel.frame.height == TimerAlertModel.rowHeight + 2 * margin && again.isEmpty, "stopping one leaves the other")
    click(panel.frame.width - margin - 105, margin + TimerAlertModel.rowHeight / 2, in: panel)
    check(panels().isEmpty && again == [pasta], "a timer can start again from the alert")
    let heard = sounds
    settle(1.7)
    check(sounds == heard, "then it is silent")

    // In the capsule, with the keys and the clicks of the user.
    let suite = "TimerChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let center = TimerCenter(defaults: defaults)
    let middle = CGPoint(x: area.midX, y: area.midY)
    let search = WebSearchCoordinator(
        pointerLocation: { middle }, engine: { .google }, options: { SearchOptions(startsTimers: true) }, size: { 1 },
        timers: center, notes: NoteBook(support: URL(fileURLWithPath: "/dev/null"), defaults: defaults), catalog: ApplicationCatalog()
    )
    func press(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) {
        let panel = panels()[0]
        panel.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!)
        settle()
    }
    for text in ["timer 10 min pasta", "timer 3 tè", "timer 1h"] {
        search.toggle(text: text) { _ in }
        settle()
        press(36, "\r")
    }
    check(center.timers.map(\.name) == ["tè", "pasta", ""] && panels().isEmpty, "Return starts the timer and closes the capsule")
    search.toggle(text: "timer") { _ in }
    settle()
    press(125, "")
    press(51, "\u{7F}", .command)
    check(center.timers.map(\.name) == ["tè", ""] && panels().count == 1, "⌘⌫ removes the chosen timer, and the capsule stays open")
    let list = panels()[0]
    let row = list.frame.height - margin - CapsuleStyle.height - WebSearchModel.rowHeight / 2
    click(list.frame.width - margin - WebSearchModel.listInset - 22, row, in: list)
    check(center.timers.map(\.name) == [""] && panels().count == 1, "the ✕ removes its timer")
    press(36, "\r")
    check(center.timers.count == 1 && panels().isEmpty, "Return on a running timer closes the capsule without removing it")
    search.toggle(text: "sveglio 2 ore") { _ in }
    settle()
    press(36, "\r")
    check(center.timers.awake?.duration == 7_200 && panels().isEmpty && assertions().contains("PreventUserIdleDisplaySleep"), "Return keeps the Mac awake and closes the capsule")
    search.toggle(text: "sveglio") { _ in }
    settle()
    press(51, "\u{7F}", .command)
    check(center.timers.awake == nil && !assertions().contains("PreventUserIdleDisplaySleep"), "⌘⌫ lets it sleep again")
    search.close()
}

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    if CommandLine.arguments.contains("--windows") {
        NSApplication.shared.finishLaunching()
        checkAlert()
        exit(0)
    }
    checkRequests()
    checkAwakeRequests()
    checkCenter()
    checkAwake()
    checkReminders()
    checkBeats()
    checkRealReminder()
    do { try checkSounds() } catch { fatalError("FAIL: \(error)") }
    checkSearch()
}
