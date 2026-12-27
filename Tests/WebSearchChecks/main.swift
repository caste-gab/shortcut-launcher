import AppKit
import ShortcutCore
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

/// Where the black capsule is on the screen, without its shadow and the empty part of its window.
@MainActor
func capsuleFrame(in panel: NSPanel, size: CGFloat = 1) -> CGRect {
    let view = panel.contentView!
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    let scale = CGFloat(image.pixelsWide) / view.bounds.width
    func isCapsule(_ x: Int, _ y: Int) -> Bool { (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.6 }
    // The window also has room for a larger capsule: this one can be anywhere in it.
    let found = stride(from: 0, to: image.pixelsHigh, by: 6).lazy.flatMap { y in stride(from: 0, to: image.pixelsWide, by: 6).lazy.map { (x: $0, y: y) } }
        .first { isCapsule($0.x, $0.y) }!
    let line = found.y + Int(size * CapsuleStyle.height / 2 * scale)
    let across = (0..<image.pixelsWide).filter { isCapsule($0, line) }
    let middle = (across.first! + across.last!) / 2
    let columns = (0..<image.pixelsWide).filter { isCapsule($0, line) }
    let rows = (0..<image.pixelsHigh).filter { isCapsule(middle, $0) }
    let size = CGSize(width: CGFloat(columns.last! - columns.first! + 1) / scale, height: CGFloat(rows.last! - rows.first! + 1) / scale)
    return CGRect(
        x: panel.frame.minX + CGFloat(columns.first!) / scale, y: panel.frame.maxY - CGFloat(rows.last! + 1) / scale,
        width: size.width, height: size.height
    )
}

/// Nothing is written in the settings of the user.
let noTimers = TimerCenter(defaults: UserDefaults(suiteName: "WebSearchChecks-timers")!)
let noNotes = NoteBook(support: URL(fileURLWithPath: "/dev/null"), defaults: UserDefaults(suiteName: "WebSearchChecks-notes")!)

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

func addFile(_ path: String, in home: URL, daysAgo: Double = 0) throws {
    let files = FileManager.default
    let url = home.appendingPathComponent(path)
    try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: url)
    try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysAgo * 86_400)], ofItemAtPath: url.path)
}

/// A home folder with the shapes found on a real Mac.
func makeHome() throws -> URL {
    let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("FileChecks-\(UUID().uuidString)")
    func add(_ path: String, daysAgo: Double = 0) throws { try addFile(path, in: home, daysAgo: daysAgo) }
    try add("appunti.txt", daysAgo: 3)
    try add("Documents/Casa/Fattura_2026_luglio.pdf", daysAgo: 9)
    try add("Documents/Casa/Vecchia fattura.pdf", daysAgo: 1)
    try add("Documents/Casa/Fattura agosto.pdf", daysAgo: 2)
    try add("Documents/Lavoro/Manifattura.numbers", daysAgo: 0)
    try add("Documents/Lavoro/Perche\u{0301} no.txt")
    try add("Documents/code/sito/README.md", daysAgo: 1)
    try add("Documents/code/app/README.md", daysAgo: 5)
    try add("Documents/code/sito/node_modules/pacco/README.md")
    try add("Documents/code/sito/.git/fattura")
    try add("Pictures/Libreria.photoslibrary/originals/fattura.jpg")
    try add("Library/Application Support/fattura.db")
    try add("Library/Mobile Documents/com~apple~CloudDocs/Fattura nuvola.pdf", daysAgo: 30)
    return home
}

func checkFiles() async throws {
    check(FileSearch.query(in: "!fattura") == "fattura" && FileSearch.query(in: " ! fattura luglio ") == "fattura luglio", "an exclamation mark at the start asks for files")
    check(FileSearch.query(in: "!") == "" && FileSearch.query(in: "ciao!") == nil && FileSearch.query(in: "5!") == nil, "only at the start: 5! is still a calculation")

    let home = try makeHome()
    defer { try? FileManager.default.removeItem(at: home) }
    let index = FileIndex(home: home)
    let early = await index.find("fattura")
    check(early.isEmpty, "nothing is read before it is needed")
    await index.refresh {}
    func names(_ query: String) async -> [String] { await index.find(query).map(\.name) }
    var found = await names("fattura")
    check(
        found == ["Fattura agosto.pdf", "Fattura_2026_luglio.pdf", "Fattura nuvola.pdf", "Vecchia fattura.pdf", "Manifattura.numbers"],
        "names that start with the search come first, then a word, then the middle of a word; the newest wins \(found)"
    )
    found = await names("fa")
    check(found.first == "Fattura agosto.pdf" && found.contains("Manifattura.numbers"), "two letters are enough")
    found = await names("LÙGLIO fatt")
    check(found == ["Fattura_2026_luglio.pdf"], "the words can be in any order, without accents or capitals")
    found = await names("perché")
    check(found == ["Perche\u{0301} no.txt"], "accents written in another way are the same")
    found = await names("appunti")
    check(found == ["appunti.txt"], "files directly in the home folder are found")
    found = await names("casa")
    check(found == ["Casa"], "folders are found too")
    let readme = await index.find("readme")
    check(readme.count == 2 && readme[0].folder == "Documents › code › sito", "generated and hidden folders are skipped, and each file says where it is")
    try addFile("MyReport2026.txt", in: home)
    try addFile("x-report.txt", in: home)
    try addFile("unreported.txt", in: home)
    for number in 1...9 { try addFile("Documents/copie/\(number)/reportage.txt", in: home) }
    try addFile("report.txt", in: home, daysAgo: 400)
    await index.refresh {}
    found = await names("report")
    check(
        found.prefix(2) == ["report.txt", "reportage.txt"] && Set(found[2...3]) == ["MyReport2026.txt", "x-report.txt"]
            && found[4] == "unreported.txt" && found.dropFirst(5).allSatisfy { $0 == "reportage.txt" } && found.count == 13,
        "the copies of a file come after the files with another name \(found)"
    )
    let narrowed = await index.find("readme app")
    check(narrowed.map(\.folder) == ["Documents › code › app"], "a word can name the folder of the file")
    found = await names("pdf")
    check(found.count == 4, "the kind of file is part of the name")
    found = await names("sito")
    check(found == ["sito"], "the name of a folder alone does not list all it contains")
    found = await names("") + names("zzz")
    check(found.isEmpty, "an empty search and an unknown name find nothing")
    let library = await index.find("fattura.db")
    check(library.isEmpty, "the files of the apps in the Library are left out")

    try Data().write(to: home.appendingPathComponent("Documents/Nuovo.txt"))
    try FileManager.default.removeItem(at: home.appendingPathComponent("appunti.txt"))
    await index.refresh {}
    found = await names("nuovo") + names("appunti")
    check(found == ["Nuovo.txt"], "reading again sees new files and forgets the deleted ones")

    let real = FileIndex(home: FileManager.default.homeDirectoryForCurrentUser)
    let start = Date()
    await real.refresh {}
    let project = FileManager.default.currentDirectoryPath
    let own = await real.find("websearchchecks")
    check(own.contains { $0.url.path == project + "/Tests/WebSearchChecks" }, "a file of this project is found from the home folder")
    check(Date().timeIntervalSince(start) < 5, "reading the home folder is quick")
}

@MainActor
func checkOptions() async throws {
    let suite = "SearchOptions-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let first = SearchOptions.value(from: defaults)
    check(
        first.calculates && first.startsTimers && first.takesNotes && first.controlsMusic && first.controlsMac && !first.findsFiles
            && first.keywords == SearchKeyword.starters,
        "at first calculations, timers, notes, music, and the Mac are on, files are off, and there are some keywords"
    )
    defaults.set(false, forKey: SearchOptions.calculationsKey)
    defaults.set(false, forKey: SearchOptions.timersKey)
    defaults.set(false, forKey: SearchOptions.notesKey)
    defaults.set(false, forKey: SearchOptions.musicKey)
    defaults.set(false, forKey: SearchOptions.macKey)
    defaults.set(true, forKey: SearchOptions.filesKey)
    SearchKeyword.save([], to: defaults)
    check(SearchOptions.value(from: defaults) == SearchOptions(calculates: false, findsFiles: true), "every choice is remembered, also having no keywords")

    let home = try makeHome()
    defer { try? FileManager.default.removeItem(at: home) }
    let app = InstalledApplication(name: "Fatture Pro", url: URL(fileURLWithPath: "/Fatture Pro.app"))
    func model(_ options: SearchOptions) -> WebSearchModel {
        WebSearchModel(engine: .google, applications: [app], options: options, files: FileIndex(home: home))
    }
    /// Waits until the files have been read and shown.
    func settled(_ model: WebSearchModel) async {
        for _ in 1...60 where model.isLookingForFiles { try? await Task.sleep(for: .milliseconds(50)) }
    }
    let calculator = model(SearchOptions(calculates: true, findsFiles: true))
    calculator.query = "12*8"
    guard case .calculation(let result) = calculator.results.first else { fatalError("FAIL: a calculation comes first") }
    check(result.value == 96 && calculator.selection == 0 && calculator.results.count == 2, "a calculation comes first, and the web search stays")
    calculator.query = "fatt"
    await settled(calculator)
    check(calculator.results.map(\.id) == ["/Fatture Pro.app", "web"], "without the mark there are only apps and the web")
    let plain = model(SearchOptions(calculates: false, findsFiles: false))
    plain.query = "!fattura"
    check(plain.results.map(\.id) == ["web"] && !plain.isLookingForFiles, "with the files off the mark is ordinary text")

    let finder = model(SearchOptions(calculates: true, findsFiles: true))
    finder.query = "!"
    check(finder.results.isEmpty && finder.message == .writeName, "the mark alone explains what to write")
    finder.query = "!fattura"
    await settled(finder)
    check(
        finder.results.count == 5 && finder.selection == 0 && finder.results[0].url?.lastPathComponent == "Fattura agosto.pdf" && finder.message == nil,
        "after the mark there are only files, and Return opens the best one"
    )
    check(finder.size.height <= WebSearchModel.largestSize.height, "the capsule has room for the files")
    finder.moveSelection(by: 1)
    let chosen = finder.selected?.id
    await finder.readFilesAgain()
    check(finder.selected?.id == chosen, "reading the files again does not move what the arrows chose")
    for number in 1...30 { try addFile("Documents/Elenco \(number).txt", in: home) }
    await finder.readFilesAgain()
    finder.query = "!elenco"
    await settled(finder)
    check(
        finder.results.count == 30 && finder.size.height == WebSearchModel.largestSize.height,
        "every file can be reached by scrolling, in a capsule that stays small"
    )
    finder.query = "!fattura"
    await settled(finder)
    finder.query = "!fattura 2026"
    check(finder.results.map { $0.url?.lastPathComponent } == ["Fattura_2026_luglio.pdf"], "typing more drops at once the files that no longer match")
    finder.query = "!zzz"
    await settled(finder)
    check(finder.results.isEmpty && finder.message == .nothingFound, "it says when no file is found")
    finder.query = "!fattura"
    await settled(finder)
    let height = finder.size.height
    finder.query = "!fattura 2026"
    check(finder.results.count == 1 && finder.size.height == height, "with files the height waits for the final results, so it changes once")
    await settled(finder)
    check(finder.size.height < height, "then it follows them")
    finder.query = "fatt"
    check(finder.results.map(\.id) == ["/Fatture Pro.app", "web"] && finder.message == nil, "without the mark the ordinary results return")
}

/// "yt gatti" searches gatti on YouTube.
@MainActor
func checkKeywords() {
    let youTube = SearchKeyword(word: "yt", name: "YouTube", address: "https://www.youtube.com/results?search_query=%s")
    check(
        youTube.url(for: "gatti & cani + 100%")?.absoluteString
            == "https://www.youtube.com/results?search_query=gatti%20%26%20cani%20%2B%20100%25",
        "the site receives exactly the words after the keyword"
    )
    let path = SearchKeyword(word: "d", name: "", address: "example.com/dizionario/%25s/")
    check(
        path.url(for: "così/no")?.absoluteString == "https://example.com/dizionario/cos%C3%AC%2Fno/" && path.title == "example.com",
        "the address can be copied from a browser, and without a name the site is called by its address"
    )
    check(
        SearchKeyword.starters.count == 3 && SearchKeyword.starters.allSatisfy { $0.url(for: "prova")?.scheme == "https" },
        "the first keywords have a working address"
    )

    func problem(_ word: String, _ address: String, others: [SearchKeyword] = []) -> SearchKeywordError? {
        do { _ = try SearchKeyword.checked(word: word, name: "", address: address, others: others) } catch { return error as? SearchKeywordError }
        return nil
    }
    let good = "https://example.com/?q=%s"
    check(problem("yt", good) == nil && problem(" yt ", " \(good) ") == nil, "a word and an address are enough")
    check([" ", "due parole", "!a"].allSatisfy { problem($0, good) == .word }, "the keyword is one word, and leaves the files their mark")
    check(problem("YT", good, others: [youTube]) == .duplicate, "a keyword belongs to one site, whatever its capitals")
    check(problem("a", "https://example.com/") == .placeholder, "the address must say where the search goes")
    check(
        ["", "%s", "https://%s.example.com/", "file:///tmp/%s", "javascript:alert(%s)", "ciao %s"].allSatisfy { problem("a", $0) == .address },
        "only the address of a site is accepted"
    )

    let model = WebSearchModel(engine: .google, applications: [], options: SearchOptions(calculates: true, keywords: [youTube]))
    model.query = "YT gatti siamesi"
    guard case .site(let text, let keyword, let url) = model.selected else { fatalError("FAIL: the keyword comes first") }
    check(
        text == "gatti siamesi" && keyword == youTube && url == youTube.url(for: "gatti siamesi") && model.results.map(\.id) == ["site", "web"],
        "the site of the keyword comes first, and the ordinary search stays"
    )
    model.query = "yt 12*8"
    check(model.results.map(\.id) == ["site", "web"], "what follows the keyword goes to the site as it is")
    for ordinary in ["yt", "yt ", "ytong casa", "video yt gatti"] {
        model.query = ordinary
        check(model.results.map(\.id) == ["web"], "«\(ordinary)» is an ordinary search")
    }

    let suite = "SearchKeywords-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let list = SearchKeywordList(defaults: defaults)
    list.beginEditing()
    list.editor?.word = "es"
    list.editor?.address = "example.com/?q=%s"
    list.saveEditor()
    check(list.editor == nil && list.keywords.count == 4 && SearchOptions.value(from: defaults).keywords == list.keywords, "a new keyword is saved")
    list.beginEditing(list.keywords[3])
    list.editor?.word = "yt"
    list.saveEditor()
    check(list.editor?.problem == .duplicate && list.keywords[3].word == "es", "a mistake is explained and nothing changes")
    list.editor?.word = "esempio"
    list.saveEditor()
    check(list.keywords.map(\.word).last == "esempio" && list.keywords.count == 4, "a keyword can be changed in its place")
    list.delete(list.keywords[0])
    check(SearchKeywordList(defaults: defaults).keywords.map(\.word) == list.keywords.map(\.word) && list.keywords.count == 3, "a deleted keyword does not come back")
}

@MainActor
func checkConversion() {
    let model = WebSearchModel(engine: .google, applications: [], options: SearchOptions(calculates: true))
    model.query = "10 km in miglia"
    guard case .conversion(let conversion) = model.selected else { fatalError("FAIL: a conversion comes first") }
    check(abs(conversion.value - 6.2137) < 0.001 && model.results.count == 2, "a conversion comes first, and the web search stays")
    let off = WebSearchModel(engine: .google, applications: [])
    off.query = "10 km in miglia"
    check(off.results.map(\.id) == ["web"], "conversions follow the switch of the calculations")
}

/// The shortcuts of the user appear beside the apps.
@MainActor
func checkShortcuts() {
    func shortcut(_ name: String, _ action: ShortcutAction, _ code: UInt16) -> ShortcutDefinition {
        ShortcutDefinition(name: name, action: action, hotKey: ShortcutHotKey(keyCode: code, modifiers: .command, keyLabel: "A"))
    }
    let calculator = InstalledApplication(name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"))
    let work = shortcut("Lavoro", .openWebsite(url: "https://example.com"), 1)
    let same = shortcut("Calculator", .openApplication(path: "/Calculator.app"), 2)
    let own = shortcut("Ricerca magica", .searchWeb, 3)
    let calls = shortcut("Calcio in TV", .openWebsite(url: "https://example.com/tv"), 4)
    let late = shortcut("Prezzi calcolati", .openWebsite(url: "https://example.com/3"), 5)
    let shortcuts = [work, same, own, calls, late]
    let model = WebSearchModel(engine: .google, applications: [calculator], shortcuts: shortcuts)
    func ids(_ query: String) -> [String] { model.query = query; return model.results.map(\.id) }
    func id(_ shortcut: ShortcutDefinition) -> String { SearchResult.shortcut(shortcut).id }
    check(ids("lav") == [id(work), "web"], "a shortcut is found by its name")
    check(ids("calc") == [id(calls), calculator.url.path, id(late), "web"], "shortcuts and apps are in one list, the best match first; a shortcut that only opens a listed app is not repeated")
    check(ids("calculator") == [calculator.url.path, "web"] && ids("ricerca") == ["web"], "the search does not offer itself")
    check(ids("example").count == 1, "the address of a shortcut does not count, or any search would show unrelated ones")
    let many = (0..<9).map { shortcut("Prova \($0)", .convertFile, UInt16($0)) }
    let crowded = WebSearchModel(engine: .google, applications: [], shortcuts: many)
    crowded.query = "prova"
    check(crowded.results.count == 6, "at most five are shown before the web search")

    let area = NSScreen.main!.visibleFrame
    var (ran, opened, panels): ([UUID], [URL], Int) = ([], [], -1)
    let coordinator = WebSearchCoordinator(
        pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, engine: { .google }, options: { SearchOptions() },
        timers: noTimers, notes: noNotes, catalog: ApplicationCatalog(applications: [calculator])
    )
    coordinator.toggle(shortcuts: shortcuts, onRun: { panels = openPanels().count; ran.append($0) }) { opened.append($0) }
    settle()
    (openPanels()[0].firstResponder as? NSTextView)?.insertText("lavoro", replacementRange: NSRange(location: 0, length: 0))
    settle(0.1)
    press(36, "\r", in: openPanels()[0])
    check(ran == [work.id] && opened.isEmpty && panels == 0, "Return runs the shortcut once the capsule is closed")
}

/// Holding ⌘ shows an app or a file in the Finder. The keys go through the app, like real ones.
@MainActor
func checkFinder() {
    let area = NSScreen.main!.visibleFrame
    let calculator = InstalledApplication(name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"))
    var (opened, shown, copied): ([URL], [URL], [String]) = ([], [], [])
    let coordinator = WebSearchCoordinator(
        pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, engine: { .google },
        options: { SearchOptions(calculates: true, findsFiles: false) }, copy: { copied.append($0) },
        showInFinder: { shown.append($0) }, timers: noTimers, notes: noNotes, catalog: ApplicationCatalog(applications: [calculator])
    )
    func search(_ text: String, flags: NSEvent.ModifierFlags) {
        coordinator.toggle { opened.append($0) }
        settle()
        let panel = openPanels()[0]
        (panel.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        NSApplication.shared.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        )!)
        settle(0.1)
    }
    search("calc", flags: .command)
    check(shown == [calculator.url] && opened.isEmpty && openPanels().isEmpty, "⌘ and Return show an app in the Finder instead of opening it")
    search("calc", flags: [])
    check(shown.count == 1 && opened == [calculator.url], "Return alone still opens it")
    search("12*8", flags: .command)
    search("meteo", flags: .command)
    check(
        shown.count == 1 && copied == ["96"] && opened.last?.host == "www.google.com",
        "a calculation and a web search have nothing to show in the Finder, so ⌘ changes nothing"
    )

    let model = WebSearchModel(engine: .google, applications: [calculator])
    model.query = "calc"
    check(!model.selectionShowsInFinder, "the capsule says App at first")
    model.isCommandDown = true
    check(model.selectionShowsInFinder, "holding ⌘ announces the Finder")
    model.moveSelection(by: 1)
    check(!model.selectionShowsInFinder, "but not for the web search")
}

/// Near the bottom of the screen there is no room below the pointer.
@MainActor
func checkPlace() {
    let area = NSScreen.main!.visibleFrame
    for (y, place) in [(area.minY + 5, "bottom"), (area.midY, "middle"), (area.maxY - 5, "top")] {
        let coordinator = WebSearchCoordinator(
            pointerLocation: { CGPoint(x: area.midX, y: y) }, engine: { .google },
            options: { SearchOptions(calculates: true, findsFiles: true) }, timers: noTimers, notes: noNotes, catalog: ApplicationCatalog()
        )
        coordinator.toggle { _ in }
        settle()
        let panel = openPanels()[0]
        let top = capsuleFrame(in: panel).maxY
        (panel.firstResponder as? NSTextView)?.insertText("a", replacementRange: NSRange(location: 0, length: 0))
        settle(0.4)
        let lowest = panel.frame.minY + TerminalCapsuleMetrics.shadowMargin
        check(capsuleFrame(in: panel).maxY == top && lowest >= area.minY, "with the pointer at the \(place), the field does not move and the results fit")
        coordinator.close()
    }
}

@MainActor
func checkCopy() {
    let area = NSScreen.main!.visibleFrame
    var copied: [String] = []
    var opened: [URL] = []
    let coordinator = WebSearchCoordinator(
        pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, engine: { .google },
        options: { SearchOptions(calculates: true, findsFiles: false) }, copy: { copied.append($0) },
        timers: noTimers, notes: noNotes, catalog: ApplicationCatalog()
    )
    coordinator.toggle { opened.append($0) }
    settle()
    (openPanels()[0].firstResponder as? NSTextView)?.insertText("√16+1", replacementRange: NSRange(location: 0, length: 0))
    settle(0.1)
    press(36, "\r", in: openPanels()[0])
    check(copied == ["5"] && opened.isEmpty && openPanels().isEmpty, "Return copies the result of a calculation and closes the capsule")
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
        timers: noTimers, notes: noNotes, catalog: ApplicationCatalog(applications: [calculator, calendar])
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
    let visible = capsuleFrame(in: panel)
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
    let closed = capsuleFrame(in: growing)
    func write(_ text: String) -> CGRect {
        let field = growing.firstResponder as? NSTextView
        field?.selectAll(nil)
        field?.insertText(text, replacementRange: field!.selectedRange())
        settle(0.4)
        return capsuleFrame(in: growing)
    }
    let (three, one, two, none) = (write("cal"), write("xyz"), write("12*8"), write(""))
    let row = WebSearchModel.rowHeight
    check(
        three.height == closed.height + 3 * row + WebSearchModel.listInset && one.height == three.height - 2 * row
            && two.height == three.height - row && none.height == closed.height,
        "the height follows the results"
    )
    check(
        [three, one, two, none].allSatisfy { $0.minX == closed.minX && $0.width == closed.width && $0.maxY == closed.maxY },
        "the width and the place of the field never change"
    )
    let empty = CGPoint(x: closed.midX, y: closed.minY - 60)
    check(
        growing.frame.contains(empty)
            && NSWindow.windowNumber(at: empty, belowWindowWithWindowNumber: 0) != growing.windowNumber
            && NSWindow.windowNumber(at: CGPoint(x: closed.midX, y: closed.midY), belowWindowWithWindowNumber: 0) == growing.windowNumber,
        "the empty part of the window leaves the clicks to what is under it"
    )
    type("cal")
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
    check(model.results.isEmpty, "an empty search has no results")

    let large = WebSearchCoordinator(
        pointerLocation: { pointer }, engine: { .google }, options: { SearchOptions() }, size: { 1.5 },
        timers: noTimers, notes: noNotes, catalog: ApplicationCatalog(applications: [calculator, calendar])
    )
    large.toggle { _ in }
    settle()
    (openPanels()[0].firstResponder as? NSTextView)?.insertText("cal", replacementRange: NSRange(location: 0, length: 0))
    settle(0.4)
    let grown = capsuleFrame(in: openPanels()[0], size: 1.5)
    let font = (openPanels()[0].firstResponder as? NSTextView)?.font?.pointSize
    check(
        abs(grown.width - 1.5 * three.width) <= 1 && abs(grown.height - 1.5 * three.height) <= 1 && font == 21,
        "the size chosen in Settings applies to the search, text and results included \(grown.size) \(font ?? 0)"
    )
    large.close()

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
    checkKeywords()
    checkConversion()
    checkShortcuts()
    // The places are measured without the bounce, which has a check of its own.
    UserDefaults.standard.set(false, forKey: Motion.key)
    checkCapsule()
    checkCopy()
    checkFinder()
    checkPlace()
    checkEngineMenu()
    UserDefaults.standard.removeObject(forKey: Motion.key)
}
Task { @MainActor in
    do {
        try await checkFiles()
        try await checkOptions()
    } catch { fatalError("FAIL: \(error)") }
    exit(0)
}
RunLoop.main.run()
