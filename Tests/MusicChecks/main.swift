import AppKit
import ShortcutCore

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) rethrows {
    guard try condition() else {
        print("FAIL: \(message)")
        exit(1)
    }
    print("PASS: \(message)")
}

@MainActor func settle(_ time: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(time)) }

/// What the Mac would answer.
func answer(
    title: String = "Canzone", artist: String = "Cantante", album: String = "Disco", isPlaying: Bool = true,
    duration: Double? = 200, elapsed: Double? = 50, age: Double = 0, rate: Double? = 1,
    app: String = "com.apple.Music", name: String = "Musica"
) -> Data {
    var values: [String: Any] = [
        "title": title, "artist": artist, "album": album, "playing": isPlaying, "app": app, "name": name,
        "time": Date().timeIntervalSince1970 - age
    ]
    values["duration"] = duration
    values["elapsed"] = elapsed
    values["rate"] = rate
    return try! JSONSerialization.data(withJSONObject: values)
}

/// A player that only remembers what it was asked.
@MainActor
final class FakePlayer {
    nonisolated(unsafe) var answer: Data?
    nonisolated(unsafe) var reads = 0
    var asked: [String] = []

    init(_ answer: Data?) { self.answer = answer }

    var player: NowPlayingCenter.Player {
        NowPlayingCenter.Player(
            read: { [self] in reads += 1; return answer },
            send: { [self] in asked.append("\($0)") },
            seek: { [self] in asked.append("seek \(Int($0.rounded()))") }
        )
    }
}

@MainActor
func checkAnswers() throws {
    let now = Date()
    let song = try NowPlaying.read(answer(age: 10))!
    check(song.title == "Canzone" && song.detail == "Cantante · Disco" && song.application == "Musica" && song.isPlaying, "Read what is playing")
    check(abs(song.position(at: now)! - 60) < 0.5, "While it plays the position goes on by itself")
    let slow = try NowPlaying.read(answer(age: 10, rate: 2))!
    check(abs(slow.position(at: now)! - 70) < 0.5, "Also at double speed")
    let paused = try NowPlaying.read(answer(isPlaying: false, age: 10))!
    check(!paused.isPlaying && abs(paused.position(at: now)! - 50) < 0.5, "In pause it stays where it is")
    try check(NowPlaying.read(answer(elapsed: 190, age: 500))!.position(at: now) == 200, "It never goes past the end")
    try check(NowPlaying.read(answer(duration: nil))!.position(at: now) == nil, "A live stream has no position")
    try check(NowPlaying.read(answer(duration: 0))!.position(at: now) == nil, "Nor something without a length")
    let video = try NowPlaying.read(answer(title: "", artist: "", album: "", app: "com.colliderli.iina", name: "IINA"))!
    check(video.title == "IINA" && video.detail == nil, "Without a title there is the name of the app")
    try check(NowPlaying.read(answer(artist: "", album: ""))!.detail == "Musica", "Without an artist the app is below the title")
    try check(NowPlaying.read(Data(#"{"nothing":true}"#.utf8)) == nil, "Nothing is playing")
    check((try? NowPlaying.read(Data("errore".utf8))) == nil, "An answer that is not one is refused")

    check(["musica", "Music", " MÚSICA ", "música"].allSatisfy(MusicRequest.matches), "The word in English, Italian, or Spanish, however it is written")
    check(["musical", "mus", "musica rock", "la musica", ""].allSatisfy { !MusicRequest.matches($0) }, "Other words are an ordinary search")
    check(["mus", "musi", "musica", "Mús"].allSatisfy(MusicRequest.isStarting) && ["mu", "m", "", "musei", "museo"].allSatisfy { !MusicRequest.isStarting($0) }, "It gets ready while the word is being written")
}

@MainActor
func checkCenter() {
    let fake = FakePlayer(answer())
    let center = NowPlayingCenter(player: fake.player)
    var isOpen = true
    center.start { isOpen }
    check(center.state == .reading, "At first it does not know")
    settle(0.2)
    guard case .item(let song) = center.state else { return check(false, "Then it reads what is playing") }
    check(song.title == "Canzone" && fake.reads == 1, "Then it reads what is playing")
    center.start { isOpen }; settle(0.2)
    check(fake.reads == 1, "Starting twice does not read twice")

    fake.answer = answer(isPlaying: false)
    center.toggle()
    if case .item(let song) = center.state { check(!song.isPlaying && fake.asked == ["pause"], "Pausing shows at once") }
    settle(0.6)
    if case .item(let song) = center.state { check(!song.isPlaying && fake.reads == 2, "and it is read again soon after") }
    fake.answer = answer()
    center.toggle(); settle(0.6)
    check(fake.asked.last == "play", "Then it goes on")
    center.go(to: .next); center.go(to: .previous); settle(0.1)
    check(fake.asked.suffix(2) == ["next", "previous"], "Next and previous")
    center.skip(by: 10)
    check(["seek 60", "seek 61"].contains(fake.asked.last), "Ten seconds later")
    center.skip(by: -100)
    check(fake.asked.last == "seek 0", "Not before the start")
    center.skip(by: 1_000)
    check(fake.asked.last == "seek 200", "Nor after the end")
    fake.answer = nil; settle(1.6)
    if case .item = center.state { check(true, "One answer that is missing does not hide the song") } else { check(false, "One answer that is missing does not hide the song") }

    isOpen = false; settle(1.3)
    let reads = fake.reads; settle(1.3)
    check(fake.reads == reads, "With the capsule closed nothing is read")

    let silent = NowPlayingCenter(player: FakePlayer(Data(#"{"nothing":true}"#.utf8)).player)
    silent.start { true }; settle(0.2)
    check(silent.state == .nothing, "It says when nothing is playing")
    silent.toggle(); silent.go(to: .next); silent.skip(by: 10)
    check(silent.state == .nothing, "and there is nothing to control")
    let closed = NowPlayingCenter(player: FakePlayer(nil).player)
    closed.start { true }; settle(0.2)
    check(closed.state == .unreadable, "It says when macOS does not answer")
    silent.stop(); closed.stop()
}

@MainActor
func checkSearch() throws {
    let app = InstalledApplication(name: "Musica", url: URL(fileURLWithPath: "/System/Applications/Music.app"))
    let model = WebSearchModel(engine: .google, applications: [app], options: SearchOptions(controlsMusic: true))
    model.query = "musica"
    check(model.results.isEmpty && model.message == nil, "Until it knows, Return does nothing")
    let song = try NowPlaying.read(answer())!
    model.player = .item(song)
    check(model.results.map(\.id) == ["music", app.url.path, "web"] && model.selection == 0, "What is playing comes first, then the app and the web")
    let tall = model.size.height
    model.moveSelection(by: 1)
    var paused = song; paused.isPlaying = false
    model.player = .item(paused)
    check(model.selection == 1, "A change does not move the choice")
    model.player = .nothing
    check(model.message == .nothingPlaying && model.results.map(\.id) == [app.url.path, "web"], "With nothing playing it says so, and Return opens the app")
    check(model.size.height == tall - WebSearchModel.rowHeight, "There is room for the message and for the results")
    model.player = .unreadable
    check(model.message == .musicUnreadable, "It says when it cannot know")
    model.player = .item(song); model.query = "musical"
    check(!model.results.contains { $0.id == "music" } && model.message == nil, "Another word is an ordinary search")
    let off = WebSearchModel(engine: .google, applications: [app], options: SearchOptions(controlsMusic: false))
    off.player = .item(song); off.query = "musica"
    check(off.results.map(\.id) == [app.url.path, "web"], "When it is off the word is an ordinary one")
    let guide = WebSearchModel(engine: .google, applications: [], options: SearchOptions(calculates: true, startsTimers: true, takesNotes: true, controlsMusic: true, findsFiles: true, keywords: SearchKeyword.starters))
    guide.query = "?"
    check(guide.results.contains { if case .guide(let item) = $0 { item.text == "musica" } else { false } }, "The guide speaks of it")
    check(guide.size.height <= WebSearchModel.largestSize.height && CGFloat(guide.results.count) * WebSearchModel.rowHeight < guide.size.height, "and has room for every row")
}

@MainActor
func checkCapsule() {
    let fake = FakePlayer(answer())
    let defaults = UserDefaults(suiteName: "MusicChecks")!
    defer { defaults.removePersistentDomain(forName: "MusicChecks") }
    let area = NSScreen.main!.visibleFrame, folder = FileManager.default.temporaryDirectory.appendingPathComponent("music-\(UUID().uuidString)")
    var options = SearchOptions(controlsMusic: true), opened: [URL] = []
    let search = WebSearchCoordinator(
        pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, engine: { .google }, options: { options }, size: { 1 }, copy: { _ in },
        timers: TimerCenter(defaults: defaults), notes: NoteBook(support: folder, defaults: defaults), catalog: ApplicationCatalog(),
        files: FileIndex(home: folder), music: NowPlayingCenter(player: fake.player)
    )
    var capsule: NSWindow? { NSApp.windows.first { $0 is FloatingCapsulePanel && $0.isVisible } }
    func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ text: String = "") {
        guard let capsule else { return }
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: capsule.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
        )!
        NSApp.sendEvent(event); settle(0.15)
    }
    search.toggle(showing: .music) { opened.append($0) }; settle(0.6)
    check(capsule != nil && fake.reads > 0, "The action opens the capsule on what is playing")
    press(36, [], "\r")
    check(fake.asked == ["pause"] && capsule != nil, "Return pauses, and the capsule stays")
    press(124); press(123)
    check(fake.asked.suffix(2) == ["next", "previous"], "The arrows change song")
    settle(1.2); press(124, .command)
    check(fake.asked.last!.hasPrefix("seek "), "With Command they move by ten seconds")
    press(36, .command, "\r"); settle(0.2)
    check(capsule == nil && opened.map(\.lastPathComponent) == ["Music.app"], "Command-Return opens the app that is playing")
    options.controlsMusic = false
    search.toggle(showing: .music) { _ in }; settle(0.5)
    press(36, [], "\r")
    check(fake.asked.last == "play" || fake.asked.last == "pause", "The action works also when the word is off")
    search.toggle(showing: .music) { _ in }; settle(0.2)
    check(capsule == nil, "The hotkey pressed again closes it")
}

@main
@MainActor
enum MusicChecks {
    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        UserDefaults.standard.set("it", forKey: AppLanguage.key)
        defer { UserDefaults.standard.removeObject(forKey: AppLanguage.key) }
        if CommandLine.arguments.contains("--windows") {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            UserDefaults.standard.set(false, forKey: Motion.key)
            defer { UserDefaults.standard.removeObject(forKey: Motion.key) }
            checkCapsule()
        } else {
            try checkAnswers()
            checkCenter()
            try checkSearch()
        }
    }
}
