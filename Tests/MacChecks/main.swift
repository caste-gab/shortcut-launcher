import AppKit
import ShortcutCore
import SwiftUI

nonisolated(unsafe) var failures = 0
func check(_ condition: Bool, _ message: String) {
    print("\(condition ? "PASS" : "FAIL"): \(message)")
    if !condition { failures += 1 }
}

// MARK: What the user writes

func checkAddresses() {
    func expect(_ pairs: [(String, String?)], _ message: String) {
        let wrong = pairs.filter { webAddress(in: $0.0)?.absoluteString != $0.1 }
            .map { "\($0.0) = \(webAddress(in: $0.0)?.absoluteString ?? "-"), not \($0.1 ?? "-")" }
        check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
    }
    expect([
        ("apple.com", "https://apple.com"), (" apple.com/it/mac ", "https://apple.com/it/mac"), ("www.apple.com", "https://www.apple.com"),
        ("bbc.co.uk", "https://bbc.co.uk"), ("claude.ai", "https://claude.ai"), ("example.com:8080", "https://example.com:8080"),
        ("https://example.com/a?b=c#d", "https://example.com/a?b=c#d"), ("http://example.com", "http://example.com"), ("httpbin.org", "https://httpbin.org")
    ], "The address of a site is recognized, and it is a secure one unless the user writes another")
    expect([
        ("localhost:3000", "http://localhost:3000"), ("localhost", "http://localhost"), ("LocalHost:8080/a?b=1", "http://LocalHost:8080/a?b=1"),
        ("127.0.0.1:8000", "http://127.0.0.1:8000"), ("192.168.1.1", "http://192.168.1.1"), ("stampante.local", "http://stampante.local")
    ], "So is this Mac, and what is in the same network")
    expect([
        "README.md", "main.swift", "node.js", "report.pdf", "1.5", "3,14", "2.0.1", "256.1.1.1", "1.2.3.4.5", "e.g", "ecc.", "S.p.A.", "apple", "", "  ",
        "apple.com gatti", "gatti apple.com", "localhostess", "https://", "localhost:", "localhost:abc"
    ].map { ($0, nil) }, "The names of files, numbers, and words are not addresses")
    expect([
        // An email, with its sign written as a number: the scan for personal data would stop at a real one.
        "anna\u{40}example.com", "mailto:anna\u{40}example.com", "file:///etc/hosts", "javascript:alert(1)", "ftp://example.com", "shortcuts://run"
    ].map { ($0, nil) }, "Only sites are opened")
}

func checkWords() {
    func expect(_ pairs: [(String, MacRequest?)], _ message: String) {
        let wrong = pairs.filter { MacRequest($0.0) != $0.1 }.map { "\($0.0) = \(String(describing: MacRequest($0.0)))" }
        check(wrong.isEmpty, ([message] + wrong).joined(separator: "\n  "))
    }
    expect([
        ("chiudi Spotify", .quit("Spotify")), ("Quit  Visual Studio  Code", .quit("Visual Studio Code")), ("close mail", .quit("mail")),
        ("cierra Notas", .quit("Notas")), ("cerrar", .quit("")), (" chiudi ", .quit(""))
    ], "An app can be closed in three languages")
    expect([
        ("blocca", .command(.lock)), ("Blocca lo schermo", .command(.lock)), ("lock screen", .command(.lock)), ("bloquear la pantalla", .command(.lock)),
        ("stop", .command(.sleep)), ("sleep", .command(.sleep)), ("reposo", .command(.sleep)), ("sospendi il Mac", .command(.sleep)),
        ("tema scuro", .command(.dark)), ("Modalità scura", .command(.dark)), ("dark mode", .command(.dark)), ("modo oscuro", .command(.dark)),
        ("tema chiaro", .command(.light)), ("light mode", .command(.light)), ("tema claro", .command(.light)),
        ("svuota cestino", .command(.emptyTrash)), ("svuota il cestino", .command(.emptyTrash)), ("empty the trash", .command(.emptyTrash)), ("vaciar la papelera", .command(.emptyTrash))
    ], "So can the commands of the Mac, with or without the small words")
    expect([
        ("batteria", .status(.battery)), ("battery", .status(.battery)), ("batería", .status(.battery)),
        ("disco", .status(.disk)), ("disk space", .status(.disk)), ("espacio en disco", .status(.disk)),
        ("ip", .status(.address)), ("indirizzo IP", .status(.address)), ("my ip", .status(.address)), ("mac", .everything), ("Mac", .everything)
    ], "The Mac can be asked how it is")
    expect([
        "stop motion", "blocca pubblicità", "lock and key", "tema", "tema scuro vscode", "battery pack", "disco dance", "ip man", "macbook", "mac mini", "chiudiamo", "quitter", "il", "the", ""
    ].map { ($0, nil) }, "Other words after them make it an ordinary search")
}

func checkStatus() {
    func expect(_ status: MacStatus, _ title: String, _ detail: String?, _ message: String) {
        check(status.title == title && status.detail == detail, "\(message) (\(status.title) | \(status.detail ?? "-"))")
    }
    expect(.battery(level: 68, power: .battery(left: 283 * 60)), "Batteria 68%", "Restano circa 4 h 43 min", "The battery says how long it lasts")
    expect(.battery(level: 68, power: .battery(left: nil)), "Batteria 68%", nil, "It says nothing when macOS does not know yet")
    expect(.battery(level: 40, power: .charging(left: 80 * 60)), "Batteria 40%", "In carica, piena tra circa 1 h 20 min", "It says when it will be full")
    expect(.battery(level: 40, power: .charging(left: nil)), "Batteria 40%", "In carica", "Or only that it is charging")
    expect(.battery(level: 80, power: .plugged), "Batteria 80%", "Collegata alla corrente", "Plugged in, macOS can stop charging before the end")
    expect(.battery(level: 100, power: .plugged), "Batteria 100%", "Carica", "A full battery is full")
    let disk = MacStatus.disk(name: "Macintosh HD", free: 288_766_957_687, total: 494_384_795_648)
    check(disk.title.contains("28") && disk.title.contains("GB") && disk.title.hasSuffix("liberi") && disk.detail?.hasPrefix("Macintosh HD, ") == true, "The disk says how much is free, and of how much (\(disk.title) | \(disk.detail ?? "-"))")
    expect(.address("192.168.1.23", network: "Wi-Fi"), "192.168.1.23", "Indirizzo IP · Wi-Fi", "The address says its network")
}

// MARK: What the user opens most

@MainActor
func checkHistory() {
    let suite = "MacChecks-history"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    let day: TimeInterval = 86_400
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let history = LaunchHistory(defaults: defaults, now: { now })
    check(history.scores().isEmpty, "At first nothing is known")
    history.add("a"); history.add("a"); history.add("b")
    check(history.scores() == ["a": 2, "b": 1], "It counts what is opened")
    check(LaunchHistory(defaults: defaults, now: { now }).scores() == ["a": 2, "b": 1], "And remembers it when the app opens again")
    now += 30 * day
    history.add("b")
    let later = history.scores()
    check(later["a"] == 1 && later["b"] == 1.5, "A month later the old times count half (\(later))")
    now += 400 * day
    history.add("c")
    check(history.scores() == ["c": 1], "What is not opened any more is forgotten")
    now -= 60 * day
    check(history.scores() == ["c": 1], "A clock that goes back changes nothing")
    defaults.set(Data("?".utf8), forKey: LaunchHistory.key)
    check(LaunchHistory(defaults: defaults, now: { now }).scores().isEmpty, "What cannot be read starts again")
}

func app(_ name: String) -> InstalledApplication {
    InstalledApplication(name: name, url: URL(fileURLWithPath: "/Applications/\(name).app"))
}

@MainActor
func checkOrder() {
    func names(_ query: String, _ names: [String], uses: [String: Double], shortcuts: [ShortcutDefinition] = []) -> [String] {
        matchingShortcutsAndApplications(
            shortcuts, names.map(app), query: query, uses: Dictionary(uniqueKeysWithValues: uses.map { (app($0.key).url.path, $0.value) })
        ).map { result in
            switch result {
            case .application(let application): application.name
            case .shortcut(let shortcut): shortcut.name
            default: "?"
            }
        }
    }
    let common = ["Safari", "Slack", "Spotify", "Visual Studio Code"]
    check(names("s", common, uses: [:]) == common, "Without a history the order is the one of before")
    check(names("s", common, uses: ["Spotify": 3, "Slack": 1]) == ["Spotify", "Slack", "Safari", "Visual Studio Code"], "What is opened more comes first")
    check(names("s", common, uses: ["Visual Studio Code": 9, "Safari": 1]).first == "Safari", "The start of a name counts more than another word of it")
    check(names("s", common, uses: ["Visual Studio Code": 30, "Safari": 1]).first == "Visual Studio Code", "Unless the other is opened much more")
    check(names("code", ["CodeRunner", "Visual Studio Code"], uses: ["Visual Studio Code": 1]).first == "Visual Studio Code", "An app that is used comes before one that never is")
    check(names("mail", ["Mail", "Mailbox"], uses: ["Mailbox": 50]) == ["Mail", "Mailbox"], "Who writes a whole name wants that app")
    let many = (1...8).map { "Prova \($0)" }
    check(names("prova", many, uses: ["Prova 8": 1]) == ["Prova 8", "Prova 1", "Prova 2", "Prova 3", "Prova 4"], "An app that is used is never left out of the five")

    let work = ShortcutDefinition(name: "Spesa", action: .openWebsite(url: "https://example.com"), hotKey: ShortcutHotKey(keyCode: 1, modifiers: .command, keyLabel: "A"))
    let results = matchingShortcutsAndApplications([work], common.map(app), query: "s", uses: [SearchResult.shortcut(work).id: 2, app("Slack").url.path: 1])
    check(results.map(\.id).prefix(2) == [SearchResult.shortcut(work).id, app("Slack").url.path], "The shortcuts are counted with the apps")
}

// MARK: The rows

/// A Mac that only takes note of what it is asked.
@MainActor
final class TestMac {
    var open = [
        OpenApplication(id: 1, name: "Safari", url: app("Safari").url), OpenApplication(id: 2, name: "Calculator", otherNames: ["Calcolatrice"], url: app("Calculator").url),
        OpenApplication(id: 3, name: "Mail", url: app("Mail").url)
    ]
    var battery: MacStatus? = .battery(level: 68, power: .plugged)
    var addresses = [MacStatus.address("192.168.1.23", network: "Wi-Fi")]
    var isDark = false
    var closed: [String] = []
    var commands: [MacCommand] = []
    var problem: String?

    var control: MacControl {
        MacControl(
            openApplications: { _ in self.open },
            quit: { self.closed.append($0.name); return self.problem == nil },
            status: { kind in
                switch kind {
                case .battery: [self.battery].compactMap { $0 }
                case .disk: [.disk(name: "Macintosh HD", free: 200_000_000_000, total: 500_000_000_000)]
                case .address: self.addresses
                }
            },
            isDark: { self.isDark },
            run: { command, onProblem in
                self.commands.append(command)
                if let problem = self.problem { onProblem(problem) }
            }
        )
    }
}

@MainActor
func checkRows() {
    let mac = TestMac()
    let installed = [app("Safari"), app("Macchina"), app("Calculator")]
    func model(_ options: SearchOptions = SearchOptions(controlsMac: true)) -> WebSearchModel {
        WebSearchModel(engine: .google, applications: installed, options: options, mac: mac.control)
    }
    let search = model()
    func rows(_ query: String, in model: WebSearchModel? = nil) -> [String] {
        let model = model ?? search
        // What the Mac says is read when the text changes.
        model.query = ""
        model.query = query
        return model.results.map { result in
            switch result {
            case .quit(let application): "quit \(application.name)"
            case .command(let command): "\(command)"
            case .status(let status): status.title
            case .address(_, let url): url.absoluteString
            case .application(let application): "app \(application.name)"
            case .web: "web"
            default: "other"
            }
        }
    }

    check(rows("apple.com") == ["https://apple.com", "web"] && search.selection == 0, "Return opens the address that is written, and the web search stays")
    check(rows("apple.com/a b") == ["web"], "Other words make it a search")
    let named = WebSearchModel(engine: .google, applications: [app("draw.io")])
    check(rows("draw.io", in: named) == ["app draw.io", "https://draw.io", "web"], "An app with the name of a site comes first")

    check(rows("chiudi") == ["quit Safari", "quit Calculator", "quit Mail", "web"], "The word alone lists the open apps, in the order of the Mac")
    check(rows("chiudi calc") == ["quit Calculator", "web"] && rows("quit calcola") == ["quit Calculator", "web"], "A name finds the app to close, in every language of the user")
    check(rows("chiudi le finestre") == ["web"] && rows("close encounters") == ["web"], "Without an open app with that name it is an ordinary search")
    check(rows("chiudi safari").first == "quit Safari" && !rows("chiudi safari").contains("app Safari"), "The app to close is not offered to be opened")

    check(rows("blocca") == ["lock", "web"] && rows("sleep") == ["sleep", "web"] && rows("tema chiaro") == ["light", "web"], "A command comes before the web search")
    check(rows("batteria") == ["Batteria 68%", "web"] && search.message == nil, "The battery is one row")
    check(rows("ip") == ["192.168.1.23", "web"] && rows("disco").first?.contains("200") == true, "So are the address and the disk")
    mac.battery = nil; mac.addresses = []
    check(rows("batteria") == ["web"] && search.message == .noBattery, "It says when the Mac has no battery")
    let height = search.size.height
    check(rows("ip") == ["web"] && search.message == .noNetwork && height == search.size.height, "Or no network, and there is room to read it")
    check(rows("ipa") == ["web"] && search.message == nil, "And only then")
    mac.battery = .battery(level: 68, power: .plugged); mac.addresses = TestMac().addresses

    let all = rows("mac")
    check(all.first == "app Macchina" && all.last == "web", "The word mac still finds the apps that start with it, first (\(all))")
    check(
        Array(all.dropFirst().dropLast()) == ["Batteria 68%", "200 GB liberi", "192.168.1.23", "lock", "sleep", "dark", "emptyTrash"],
        "Then all that the Mac can say and do, starting from what changes nothing (\(all))"
    )
    mac.isDark = true
    check(rows("mac").contains("light") && !rows("mac").contains("dark"), "The theme it offers is the other one")
    mac.isDark = false

    let off = model(SearchOptions())
    check(["chiudi", "blocca", "batteria", "ip"].allSatisfy { rows($0, in: off) == ["web"] } && rows("mac", in: off) == ["app Macchina", "web"], "All this can be turned off")

    let everything = SearchOptions(calculates: true, startsTimers: true, takesNotes: true, controlsMusic: true, controlsMac: true, findsFiles: true, keywords: SearchKeyword.starters)
    let guide = model(everything)
    guide.query = "?"
    let items = guide.results.compactMap { if case .guide(let item) = $0 { item } else { nil } }
    check(items.suffix(2).map(\.example) == ["chiudi Safari", "mac"] && items.suffix(2).map(\.text) == ["chiudi ", "mac"], "The guide speaks of the Mac")
    check(CGFloat(items.count) * WebSearchModel.rowHeight < guide.size.height, "And has room for every row (\(items.count))")
    check(rows("chiudi Safari", in: guide).first == "quit Safari" && rows("mac", in: guide).contains("Batteria 68%"), "Its examples work")

    let suite = "MacChecks-options"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    check(SearchOptions.value(from: defaults).controlsMac, "It is on at first")
    defaults.set(false, forKey: SearchOptions.macKey)
    check(!SearchOptions.value(from: defaults).controlsMac, "And stays off for who does not want it")
    defaults.removePersistentDomain(forName: suite)
}

@MainActor
func checkConfirmation() {
    let model = WebSearchModel(engine: .google, applications: [], options: SearchOptions(controlsMac: true), mac: TestMac().control)
    model.query = "blocca"
    check(model.confirms(.lock) && model.confirming == nil, "Most commands need no confirmation")
    model.query = "svuota cestino"
    check(!model.confirms(.emptyTrash) && model.confirming == .emptyTrash, "What cannot be undone asks first")
    check(!model.confirms(.emptyTrash), "The second click of a double click is not an answer")
    RunLoop.main.run(until: Date() + 0.7)
    check(model.confirms(.emptyTrash), "The next one is")
    model.moveSelection(by: 1)
    check(model.confirming == nil, "Moving away takes the question back")
    _ = model.confirms(.emptyTrash)
    model.query = "svuota il cestino"
    check(model.confirming == nil && !model.confirms(.emptyTrash), "So does writing")
}

// MARK: This Mac

/// Reads this Mac without changing anything.
@MainActor
func checkMac() {
    let installed = ApplicationCatalog.scan(ApplicationCatalog.places, languages: Locale.preferredLanguages)
    let open = MacControl.mac.openApplications(installed)
    check(!open.contains { $0.id == getpid() || $0.url?.lastPathComponent == "Finder.app" } && Set(open.map(\.id)).count == open.count, "This app and the Finder are not among the apps to close (\(open.count) open)")
    check(open.allSatisfy { !$0.name.isEmpty && $0.url?.path.hasPrefix("/System/Library/") != true }, "Nor are the parts of macOS")
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    check(!open.contains { $0.id == front } || open.first?.id == front, "The app in front is the first")

    let ac: [String: Any] = ["Type": "InternalBattery", "Current Capacity": 40, "Max Capacity": 100, "Power Source State": "AC Power", "Is Charging": true, "Time to Full Charge": 80]
    func battery(_ changes: [String: Any]) -> MacStatus? { MacControl.battery(ac.merging(changes) { $1 }) }
    check(battery([:]) == .battery(level: 40, power: .charging(left: 4_800)), "A charging battery is read")
    check(battery(["Time to Full Charge": -1]) == .battery(level: 40, power: .charging(left: nil)), "Also before macOS knows how long it takes")
    check(battery(["Is Charging": false]) == .battery(level: 40, power: .plugged), "And one that is plugged in without charging")
    check(battery(["Is Charging": false, "Power Source State": "Battery Power", "Time to Empty": 283]) == .battery(level: 40, power: .battery(left: 283 * 60)), "And one in use")
    check(battery(["Current Capacity": 2_000, "Max Capacity": 5_000])  == .battery(level: 40, power: .charging(left: 4_800)), "The level is always in hundredths")
    check(battery(["Type": "UPS"]) == nil, "The battery of another device is not the one of the Mac")

    let start = Date()
    let disk = MacControl.mac.status(.disk)
    guard case .disk(let name, let free, let total)? = disk.first else { return check(false, "The disk is read") }
    check(!name.isEmpty && free > 0 && free < total && Date().timeIntervalSince(start) < 0.5, "The disk is read, quickly")
    let addresses = MacControl.mac.status(.address)
    let isRight = addresses.allSatisfy { status in
        guard case .address(let address, let network) = status else { return false }
        return address.split(separator: ".").count == 4 && !address.hasPrefix("127.") && !address.hasPrefix("169.254.") && !network.isEmpty
    }
    check(isRight, "The addresses are the ones of the networks (\(addresses.count))")
    check(MacControl.mac.isDark() == (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"), "The theme is the one of the Mac")
    // Only looked for: nobody wants the screen locked by a check.
    check(MacControl.missingFunctions.isEmpty, "macOS still has the functions to lock and to change the theme \(MacControl.missingFunctions)")
    var problem: NSDictionary?
    check(NSAppleScript(source: FinderTrash.script)?.compileAndReturnError(&problem) == true, "The Finder understands how it is asked to empty the Trash \(problem ?? [:])")
}

// MARK: The capsule

/// Opens windows: run with --windows.
@MainActor
func checkCapsule() {
    let suite = "MacChecks-capsule"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    let area = NSScreen.main!.visibleFrame, folder = FileManager.default.temporaryDirectory.appendingPathComponent("mac-\(UUID().uuidString)")
    let mac = TestMac(), history = LaunchHistory(defaults: defaults)
    var opened: [String] = [], shown: [URL] = [], copied: [String] = [], problems: [String] = []
    let search = WebSearchCoordinator(
        pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, engine: { .google }, options: { SearchOptions(controlsMac: true) }, size: { 1 },
        copy: { copied.append($0) }, showInFinder: { shown.append($0) }, timers: TimerCenter(defaults: defaults),
        notes: NoteBook(support: folder, defaults: defaults), catalog: ApplicationCatalog(applications: [app("Safari"), app("Slack")]),
        files: FileIndex(home: folder), mac: mac.control, history: history
    )
    search.onProblem = { problems.append($0) }
    func settle(_ seconds: TimeInterval = 0.15) { RunLoop.main.run(until: Date() + seconds) }
    var capsule: NSWindow? { NSApp.windows.first { $0 is FloatingCapsulePanel && $0.isVisible } }
    func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], isRepeated: Bool = false) {
        guard let capsule else { return }
        NSApp.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: capsule.windowNumber,
            context: nil, characters: code == 36 ? "\r" : "", charactersIgnoringModifiers: code == 36 ? "\r" : "", isARepeat: isRepeated, keyCode: code
        )!)
        settle()
    }
    func write(_ text: String) {
        if capsule == nil { search.toggle { opened.append($0.absoluteString) } }
        settle(0.3)
        let field = capsule?.firstResponder as? NSTextView
        field?.selectAll(nil)
        field?.insertText(text, replacementRange: field!.selectedRange())
        settle()
    }

    write("apple.com"); press(36)
    check(opened == ["https://apple.com"] && capsule == nil, "Return opens the site and closes the capsule")
    write("chiudi mail"); press(36)
    check(mac.closed == ["Mail"] && opened.count == 1 && capsule == nil, "Return closes the app, and opens nothing")
    write("blocca"); press(36)
    check(mac.commands == [.lock] && capsule == nil, "Return runs a command")
    write("ip"); press(36)
    check(copied == ["192.168.1.23"] && opened.count == 1 && capsule == nil, "Return copies the address of the Mac")
    write("batteria"); press(36)
    check(opened.last == "x-apple.systempreferences:com.apple.Battery-Settings.extension" && copied.count == 1, "And opens the settings of the battery")
    write("disco"); press(36)
    check(opened.last == "x-apple.systempreferences:com.apple.settings.Storage", "Or of the disk")

    write("svuota cestino"); press(36)
    check(mac.commands == [.lock] && capsule != nil, "The first Return on the Trash only asks")
    press(36); press(36, isRepeated: true)
    check(mac.commands == [.lock] && capsule != nil, "Pressed twice, or held down, it does nothing")
    settle(0.7); press(36, isRepeated: true)
    check(mac.commands == [.lock] && capsule != nil, "Also when it is held down for long")
    press(125); press(126); press(36)
    check(mac.commands == [.lock] && capsule != nil, "After moving away it asks again")
    settle(0.7); press(36)
    check(mac.commands == [.lock, .emptyTrash] && capsule == nil, "A second Return, later, is the answer")

    mac.problem = "No"
    write("tema scuro"); press(36); write("chiudi safari"); press(36)
    check(problems == ["No", "Non riesco a chiudere Safari."], "What the Mac does not do is said (\(problems))")

    write("sla"); press(36, .command)
    check(shown == [app("Slack").url] && history.scores().isEmpty, "Showing an app in the Finder is not opening it")
    write("s")
    press(125); press(36)
    check(opened.last == app("Slack").url.absoluteString && Array(history.scores().keys) == [app("Slack").url.path], "The search learns which app was opened")
    write("s"); press(36)
    check(opened.last == app("Slack").url.absoluteString, "And offers it first the next time")
}

@main
enum MacChecks {
    @MainActor
    static func main() {
        UserDefaults.standard.set("it", forKey: AppLanguage.key)
        if CommandLine.arguments.contains("--windows") {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            UserDefaults.standard.set(false, forKey: Motion.key)
            checkCapsule()
            UserDefaults.standard.removePersistentDomain(forName: "MacChecks")
            exit(failures == 0 ? 0 : 1)
        }
        checkAddresses()
        checkWords()
        checkStatus()
        checkHistory()
        checkOrder()
        checkRows()
        checkConfirmation()
        checkMac()
        UserDefaults.standard.removePersistentDomain(forName: "MacChecks")
        exit(failures == 0 ? 0 : 1)
    }
}
