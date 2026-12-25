import AppKit
import SwiftUI

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
func settle(_ seconds: TimeInterval = 0.2) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

@MainActor
func openPanels() -> [NSPanel] {
    NSApplication.shared.windows.compactMap { $0 as? FloatingCapsulePanel }.filter(\.isVisible)
}

@MainActor
func press(_ keyCode: UInt16, _ characters: String, in panel: NSPanel) {
    panel.sendEvent(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
    )!)
    settle(0.1)
}

func checkEngines() {
    let hosts = SearchEngine.allCases.compactMap { $0.url(for: "prova")?.host }
    check(
        Set(hosts).count == SearchEngine.allCases.count
            && SearchEngine.allCases.allSatisfy { $0.url(for: "prova")?.scheme == "https" },
        "every engine has its own secure address"
    )
    check(
        SearchEngine.google.url(for: "prova")?.absoluteString == "https://www.google.com/search?q=prova",
        "Google receives the search"
    )
    for engine in SearchEngine.allCases {
        for text in ["c++ & swift = 100% #1?", "perché è così", "a/b;c"] {
            // Servers read "+" as a space, so it must not appear in the address.
            let url = engine.url(for: text)
            check(
                url.map { !$0.absoluteString.contains("+") && $0.fragment == nil } == true
                    && URLComponents(url: url!, resolvingAgainstBaseURL: false)?
                        .queryItems?.map(\.value) == [text],
                "\(engine.title) receives exactly «\(text)»"
            )
        }
    }
    check(
        SearchEngine.google.url(for: "  meteo \n")?.query == "q=meteo" && SearchEngine.google.url(for: " \n") == nil,
        "outer spaces are dropped and an empty search has no address"
    )
}

/// A folder with the shapes found among real applications.
func checkCatalog() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("ApplicationChecks-\(UUID().uuidString)")
    defer { try? files.removeItem(at: root) }
    func add(_ path: String, names: [String: String] = [:]) throws {
        let resources = root.appendingPathComponent(path + "/Contents/Resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        let info = ["CFBundlePackageType": "APPL", "CFBundleIdentifier": "example.\(UUID().uuidString)"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: root.appendingPathComponent(path + "/Contents/Info.plist"))
        for (language, name) in names {
            let folder = resources.appendingPathComponent("\(language).lproj")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleDisplayName": name], format: .xml, options: 0
            ).write(to: folder.appendingPathComponent("InfoPlist.strings"))
        }
    }
    try add("A/Calculator.app", names: ["it": "Calcolatrice", "fr": "Calculette"])
    try add("A/Utilities/Disk Tool.app")
    try add("A/Outer.app/Contents/Helpers/Inner.app")
    try add("A/.Hidden.app")
    try add("A/Outer.app")
    try add("B/Extra.app")
    try Data().write(to: root.appendingPathComponent("A/Readme.txt"))

    let found = ApplicationCatalog.scan(
        [root.appendingPathComponent("A"), root.appendingPathComponent("B"), root.appendingPathComponent("A"),
         root.appendingPathComponent("Missing")],
        languages: ["en-IT", "it-IT"]
    )
    check(
        found.map(\.name) == ["Calculator", "Disk Tool", "Extra", "Outer"],
        "apps are found in every folder and subfolder, once, without hidden or inner apps"
    )
    let single = root.appendingPathComponent("B/Extra.app")
    check(
        ApplicationCatalog.scan([single, root.appendingPathComponent("B/Gone.app")], languages: []).map(\.name)
            == ["Extra"],
        "a single app can be listed without the rest of its folder"
    )
    func names(_ query: String) -> [String] { matchingApplications(found, query: query).map(\.name) }
    check(names("calc") == ["Calculator"] && names("CALCOLÀ") == ["Calculator"], "an app is found in every language of the user")
    check(names("calculette").isEmpty, "languages the user does not read are ignored")
    check(names("tool") == ["Disk Tool"] && names("disk t") == ["Disk Tool"], "any word of the name finds the app")
    check(names("ool").isEmpty && names(" ").isEmpty, "the middle of a word and an empty search find nothing")

    let many = ["Zeta Mail", "Mail", "Mailbox", "Mail Uno", "Mail Due", "Mail Tre", "Mail Sei"].map {
        InstalledApplication(name: $0, url: URL(fileURLWithPath: "/\($0).app"))
    }
    check(
        matchingApplications(many, query: "mail").map(\.name)
            == ["Mail", "Mail Due", "Mail Sei", "Mail Tre", "Mail Uno"],
        "the exact name comes first and only the best five are shown"
    )

    let start = Date()
    let real = ApplicationCatalog.scan(ApplicationCatalog.places, languages: Locale.preferredLanguages)
    check(
        real.contains { $0.url.lastPathComponent == "Calculator.app" }
            && real.contains { $0.url.lastPathComponent == "Safari.app" }
            && real.contains { $0.url.lastPathComponent == "Terminal.app" },
        "the apps of this Mac are found, including those of the system"
    )
    check(
        matchingApplications(real, query: "finder").first?.url.lastPathComponent == "Finder.app"
            && matchingApplications(real, query: "archive ut").first?.url.lastPathComponent == "Archive Utility.app",
        "the Finder and the tools macOS keeps out of the Applications folder are found too"
    )
    check(Date().timeIntervalSince(start) < 3, "finding them is quick")
}

func checkPreference() {
    let suite = "WebSearchChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(SearchEngine.value(from: defaults) == .google, "the first engine is Google")
    defaults.set(SearchEngine.duckDuckGo.rawValue, forKey: SearchEngine.key)
    check(SearchEngine.value(from: defaults) == .duckDuckGo, "the chosen engine is remembered")
    defaults.set("sconosciuto", forKey: SearchEngine.key)
    check(SearchEngine.value(from: defaults) == .google, "an unknown engine returns to the default")
}

@MainActor
final class ChosenEngine {
    var value = SearchEngine.google
}

@MainActor
func checkCapsule() {
    let area = NSScreen.main!.visibleFrame
    let pointer = CGPoint(x: area.midX, y: area.midY)
    let engine = ChosenEngine()
    let calculator = InstalledApplication(name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"))
    let calendar = InstalledApplication(name: "Calendar", url: URL(fileURLWithPath: "/Calendar.app"))
    let coordinator = WebSearchCoordinator(
        pointerLocation: { pointer }, engine: { engine.value },
        catalog: ApplicationCatalog(applications: [calculator, calendar])
    )
    var searched: [String] = []
    var panelsWhileSearching = -1
    func toggle() {
        coordinator.toggle {
            panelsWhileSearching = openPanels().count
            searched.append($0.absoluteString)
        }
        settle()
    }
    func type(_ text: String) {
        (openPanels()[0].firstResponder as? NSTextView)?
            .insertText(text, replacementRange: NSRange(location: 0, length: 0))
        settle(0.1)
    }

    // Checked before the run loop turns: letters typed right after the hotkey must not be lost.
    coordinator.toggle { _ in }
    check(openPanels().first?.firstResponder is NSTextView, "the field has the keyboard at once")
    coordinator.close()

    toggle()
    guard let panel = openPanels().first else { fatalError("FAIL: the capsule opens") }
    let visible = panel.frame.insetBy(dx: TerminalCapsuleMetrics.shadowMargin, dy: TerminalCapsuleMetrics.shadowMargin)
    check(
        abs(visible.midX - pointer.x) < 1 && visible.maxY < pointer.y && visible.height == CapsuleStyle.height,
        "a single-line capsule opens at the pointer"
    )
    press(36, "\r", in: panel)
    check(searched.isEmpty && openPanels().count == 1, "Return does nothing while the search is empty")
    type("meteo roma")
    press(36, "\r", in: panel)
    check(searched == ["https://www.google.com/search?q=meteo%20roma"], "Return searches with the chosen engine")
    check(panelsWhileSearching == 0 && openPanels().isEmpty, "the capsule closes before the browser opens")

    engine.value = .duckDuckGo
    toggle()
    type("swift")
    press(76, "\u{3}", in: openPanels()[0])
    check(searched.last == "https://duckduckgo.com/?q=swift", "changing engine applies to the next search")

    toggle()
    let growing = openPanels()[0]
    let (top, lineHeight) = (growing.frame.maxY, growing.frame.height)
    type("cal")
    check(
        abs(growing.frame.height - lineHeight - 3 * WebSearchModel.rowHeight - WebSearchModel.listInset) < 1
            && abs(growing.frame.maxY - top) < 1,
        "typing opens the results below: the apps and the web search"
    )
    press(36, "\r", in: growing)
    check(searched.last == calculator.url.absoluteString, "Return opens the best app")
    toggle()
    type("cal")
    press(125, "", in: openPanels()[0])
    press(36, "\r", in: openPanels()[0])
    check(searched.last == calendar.url.absoluteString, "the arrow reaches the next app")
    toggle()
    type("cal")
    press(126, "", in: openPanels()[0])
    press(36, "\r", in: openPanels()[0])
    check(searched.last == "https://duckduckgo.com/?q=cal", "the web search is always the last result")

    let model = WebSearchModel(engine: .google, applications: [])
    model.query = "cal"
    check(model.results.count == 1, "without apps only the web search is offered")
    model.applications = [calculator]
    check(model.results.count == 2 && model.selection == 1, "apps found later do not change what Return does")
    model.query = "calc"
    check(model.selection == 0, "typing again selects the best result")
    model.query = "  "
    check(model.results.isEmpty && model.size.height == CapsuleStyle.height, "an empty search shows only the field")

    searched = []
    toggle()
    type("bozza")
    press(53, "\u{1b}", in: openPanels()[0])
    check(openPanels().isEmpty && searched.isEmpty, "Esc closes without searching")
    toggle()
    toggle()
    check(openPanels().isEmpty, "the same hotkey closes the open capsule")
    toggle()
    openPanels()[0].resignKey()
    settle(0.1)
    check(openPanels().isEmpty, "clicking elsewhere closes the capsule")
}

/// Clicks the menu as it appears in the settings, where every toggle is a switch.
@MainActor
func checkEngineMenu() {
    let application = NSApplication.shared
    let engine = ChosenEngine()
    let menu = ChoiceMenu(
        label: "Motore",
        selection: Binding(get: { engine.value }, set: { engine.value = $0 }),
        choices: SearchEngine.allCases,
        title: \.title
    )
        .toggleStyle(.switch)
        .frame(width: 260, height: 100)
    let window = NSWindow(
        contentRect: CGRect(x: 200, y: 200, width: 260, height: 100),
        styleMask: .titled, backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = FloatingCapsuleHostingView(rootView: menu)
    window.makeKeyAndOrderFront(nil)
    settle()

    var titles: [String] = []
    var chosen: [String] = []
    let observer = NotificationCenter.default.addObserver(
        forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
    ) { notification in
        nonisolated(unsafe) let list = notification.object as! NSMenu
        let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
            MainActor.assumeIsolated {
                titles = list.items.filter { $0.isEnabled && !$0.isHidden }.map(\.title)
                chosen = list.items.filter { $0.state == .on }.map(\.title)
                list.cancelTracking()
                if let index = list.items.firstIndex(where: { $0.title == "Bing" && $0.isEnabled }) {
                    list.performActionForItem(at: index)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
    }
    defer { NotificationCenter.default.removeObserver(observer) }
    // macOS keeps one menu open at a time, so another app can close it before it is read: click again.
    for _ in 1...5 where titles.isEmpty {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            application.postEvent(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: 130, y: 50), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            )!, atStart: false)
        }
        let deadline = Date().addingTimeInterval(2)
        while engine.value == .google, Date() < deadline {
            if let event = application.nextEvent(
                matching: .any, until: Date().addingTimeInterval(0.2), inMode: .default, dequeue: true
            ) { application.sendEvent(event) }
        }
    }

    check(titles == SearchEngine.allCases.map(\.title), "the menu lists every engine, ready to be chosen")
    check(chosen == ["Google"], "the engine in use is marked")
    check(engine.value == .bing, "choosing an engine changes it")
    window.orderOut(nil)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    checkEngines()
    do { try checkCatalog() } catch { fatalError("FAIL: \(error)") }
    checkPreference()
    checkCapsule()
    checkEngineMenu()
}
