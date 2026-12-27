import AppKit
import Combine
import ShortcutCore
import SwiftUI

enum SearchEngine: String, CaseIterable, Identifiable {
    case google
    case duckDuckGo
    case bing
    case ecosia
    case brave
    case qwant

    static let key = "searchEngine"

    static func value(from defaults: UserDefaults) -> SearchEngine {
        defaults.string(forKey: key).flatMap(SearchEngine.init) ?? .google
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        case .bing: "Bing"
        case .ecosia: "Ecosia"
        case .brave: "Brave Search"
        case .qwant: "Qwant"
        }
    }

    private var address: String {
        switch self {
        case .google: "https://www.google.com/search"
        case .duckDuckGo: "https://duckduckgo.com/"
        case .bing: "https://www.bing.com/search"
        case .ecosia: "https://www.ecosia.org/search"
        case .brave: "https://search.brave.com/search"
        case .qwant: "https://www.qwant.com/"
        }
    }

    /// The page with the results, or nil when there is nothing to search for.
    func url(for text: String) -> URL? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, var components = URLComponents(string: address) else { return nil }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        // URLComponents leaves "+" as it is, but servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

/// What the capsule finds besides the apps and the web.
struct SearchOptions: Equatable {
    static let calculationsKey = "searchCalculations"
    static let timersKey = "searchTimers"
    static let notesKey = "searchNotes"
    static let musicKey = "searchMusic"
    static let macKey = "searchMac"
    static let filesKey = "searchFiles"

    var calculates = false
    var startsTimers = false
    var takesNotes = false
    var controlsMusic = false
    var controlsMac = false
    var findsFiles = false
    var keywords: [SearchKeyword] = []
    var openFileHotKey = OpenFileHotKey.initial

    /// The files are off until the user asks for them: macOS wants a permission to show them,
    /// and some search engines give a meaning of their own to the mark.
    static func value(from defaults: UserDefaults) -> SearchOptions {
        SearchOptions(
            calculates: defaults.object(forKey: calculationsKey) as? Bool ?? true,
            startsTimers: defaults.object(forKey: timersKey) as? Bool ?? true,
            takesNotes: defaults.object(forKey: notesKey) as? Bool ?? true,
            controlsMusic: defaults.object(forKey: musicKey) as? Bool ?? true,
            controlsMac: defaults.object(forKey: macKey) as? Bool ?? true,
            findsFiles: defaults.bool(forKey: filesKey),
            keywords: SearchKeyword.value(from: defaults),
            openFileHotKey: OpenFileHotKey.value(from: defaults)
        )
    }
}

/// Something the capsule can do, with an example of how to ask for it.
struct GuideItem: Equatable {
    let systemImage: String
    let color: CapsuleColor
    let example: String
    let detail: String
    /// What Return writes in the field. Nil when it has to be turned on in Settings first.
    let text: String?

    @MainActor
    static func all(_ options: SearchOptions, engine: SearchEngine) -> [GuideItem] {
        func item(_ systemImage: String, _ color: CapsuleColor, _ example: String, _ detail: String, _ text: String?) -> [GuideItem] {
            [GuideItem(systemImage: systemImage, color: color, example: example, detail: detail, text: text)]
        }
        var items = item("magnifyingglass", .pink, "cal", tr("Trova app e shortcut, o cerca su \(engine.title)"), "")
        if options.takesNotes {
            items += item("square.and.pencil", .sun, tr("\"chiamare Anna alle 18"), tr("Salva un appunto. Con un’ora, te lo ricorda"), "\"")
        }
        items += item(
            "folder", .sun, tr("!fattura"), options.findsFiles ? tr("Trova file e cartelle. Invio li mostra, \(options.openFileHotKey.displayText) li apre") : tr("Trova file e cartelle: attivali nelle Impostazioni"),
            options.findsFiles ? "!" : nil
        )
        if options.startsTimers { items += item("timer", .coral, tr("timer 10 min tè"), tr("Avvia un timer. Solo timer li mostra tutti"), "timer" + " ") }
        if options.startsTimers { items += item("cup.and.saucer.fill", .sun, tr("sveglio 2 ore"), tr("Il Mac e lo schermo restano accesi"), tr("sveglio") + " ") }
        if options.controlsMusic { items += item("music.note", .leaf, tr("musica"), tr("Mostra cosa suona. Invio mette in pausa"), tr("musica")) }
        if options.calculates { items += item("equal", .sun, tr("15% di 80"), tr("Calcola, e converte 10 km in miglia"), tr("15% di 80")) }
        if let keyword = options.keywords.first {
            items += item("text.magnifyingglass", .pink, "\(keyword.word) \(tr("gatti"))", tr("Cerca su \(keyword.title)"), keyword.word + " ")
        }
        if options.controlsMac {
            items += item("xmark", .coral, tr("chiudi Safari"), tr("Chiude un’app. Solo chiudi le mostra tutte"), tr("chiudi") + " ")
            items += item("desktopcomputer", .sky, "mac", tr("Blocca, stop, tema, cestino, batteria, disco, ip"), "mac")
        }
        return items
    }
}

enum SearchResult: Identifiable, Equatable {
    case guide(GuideItem)
    case site(text: String, keyword: SearchKeyword, url: URL)
    case calculation(Calculation)
    case conversion(UnitConversion)
    case startTimer(duration: TimeInterval, name: String)
    case keepAwake(TimeInterval)
    case timer(RunningTimer)
    case music(NowPlaying)
    case newNote(String)
    case newReminder(String, ReminderRequest)
    case note(QuickNote, reminder: Date?)
    case restoreNote(QuickNote)
    case notesFolder(URL)
    case shortcut(ShortcutDefinition)
    case application(InstalledApplication)
    case quit(OpenApplication)
    case command(MacCommand)
    case status(MacStatus)
    case file(FoundFile)
    case address(text: String, url: URL)
    case web(text: String, url: URL)

    var id: String {
        switch self {
        case .guide(let item): "guide-\(item.example)"
        case .site: "site"
        case .calculation, .conversion: "calculation"
        case .startTimer(let duration, _): "start-\(duration)"
        case .keepAwake(let duration): "awake-\(duration)"
        case .timer(let timer): "timer-\(timer.id)"
        case .music: "music"
        case .newNote: "new-note"
        case .newReminder: "new-reminder"
        case .note(let note, _): "note-\(note.id)"
        case .restoreNote: "restore-note"
        case .notesFolder: "notes-folder"
        case .shortcut(let shortcut): "shortcut-\(shortcut.id)"
        case .application(let application): application.url.path
        case .quit(let application): "quit-\(application.id)"
        case .command(let command): "command-\(command.rawValue)"
        case .status(.battery): "battery"
        case .status(.disk): "disk"
        case .status(.address(let address, let network)): "ip-\(address)-\(network)"
        case .file(let file): file.id
        case .address: "address"
        case .web: "web"
        }
    }

    /// What the result opens: an app, a file, a web page, or a page of the System Settings. The others do something else.
    var url: URL? {
        switch self {
        case .guide, .calculation, .conversion, .startTimer, .keepAwake, .timer, .newNote, .newReminder, .note, .restoreNote, .shortcut, .music: nil
        case .quit, .command, .status(.address): nil
        case .application(let application): application.url
        case .file(let file): file.url
        case .notesFolder(let url): url
        case .status(.battery): URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
        case .status(.disk): URL(string: "x-apple.systempreferences:com.apple.settings.Storage")
        case .site(_, _, let url), .address(_, let url), .web(_, let url): url
        }
    }

    var isMusic: Bool {
        if case .music = self { true } else { false }
    }

    /// How many rows it takes.
    var height: Int { isMusic ? 2 : 1 }

    /// Has a button to remove it.
    var isRemovable: Bool {
        switch self {
        case .timer, .note: true
        default: false
        }
    }

    var isInFinder: Bool {
        switch self {
        case .application, .file: true
        default: false
        }
    }
}

/// What the capsule says in place of the results.
enum SearchMessage {
    case writeName, reading, nothingFound, writeNote, noteNotSaved, nothingPlaying, musicUnreadable, noBattery, noNetwork

    var text: String {
        switch self {
        case .writeName: tr("Scrivi il nome di un file o di una cartella")
        case .reading: tr("Cerco nella tua cartella utente…")
        case .nothingFound: tr("Nessun file trovato")
        case .writeNote: tr("Scrivi cosa ricordare")
        case .noteNotSaved: tr("Non riesco a scrivere nella cartella degli appunti")
        case .nothingPlaying: tr("Non c’è niente in riproduzione")
        case .musicUnreadable: tr("macOS non mi dice cosa sta suonando")
        case .noBattery: tr("Questo Mac non ha una batteria")
        case .noNetwork: tr("Il Mac non è in una rete")
        }
    }
}

@MainActor
final class WebSearchModel: ObservableObject {
    static let rowHeight: CGFloat = 40
    static let listInset: CGFloat = 6
    /// The rows in sight. The others are reached by scrolling: it happens with the files and the open apps.
    private static let mostRows = 10
    /// Offered when the user has not written how long.
    private static let usualDurations: [TimeInterval] = [5 * 60, 10 * 60, 25 * 60]
    private static let usualAwakeDurations: [TimeInterval] = [30 * 60, 3600, 2 * 3600]
    /// The last ones: the others are found by their words, or in their folder.
    private static let mostNotes = 6
    /// Alone, it lists what the capsule can do.
    static let guideMark = "?"
    /// The room the capsule needs at its normal size.
    static let largestSize = size(rows: mostRows, scale: CapsuleScale())

    let engine: SearchEngine
    let options: SearchOptions
    let scale: CapsuleScale
    private let shortcuts: [ShortcutDefinition]
    private let files: FileIndex
    private let mac: MacControl
    /// How much the user opens each app and shortcut, by the identifier of its result.
    private let uses: [String: Double]
    private var askedAt = Date.distantPast
    private var fileSearch: Task<Void, Never>?
    private var fileReading: Task<Void, Never>?
    private var isReadingFiles = false
    private var hasMoved = false
    private var hasReadNotes = false
    @Published private(set) var results: [SearchResult] = []
    @Published private(set) var message: SearchMessage?
    @Published private(set) var selection = 0
    /// How many rows the capsule has room for.
    @Published private var rows = 0
    /// The command that waits for a second Return, because nothing can undo it.
    @Published private(set) var confirming: MacCommand?
    /// While ⌘ is held, an app or a file is shown in the Finder instead of being opened.
    @Published var isCommandDown = false
    /// The note the user is writing, in place of the results.
    @Published var openNote: NoteEditorModel?
    /// The file the user is looking at, in place of the results.
    @Published private(set) var preview: FoundFile?
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            hasMoved = false
            confirming = nil
            fileSearch?.cancel()
            fileSearch = nil
            // Only when they are needed: they may be in a folder that macOS asks about.
            if isAboutNotes, !hasReadNotes {
                hasReadNotes = true
                readNotes()
            }
            if let fileQuery { startFileSearch(fileQuery) } else { update(keeping: nil) }
        }
    }
    /// The running timers, listed when the user writes about them.
    var timers: [RunningTimer] = [] {
        didSet { if fileQuery == nil { update(keeping: selected?.id) } }
    }
    /// The notes of the user, from the last one, listed when the user writes about them.
    var notes: [QuickNote] = [] {
        didSet { if isAboutNotes { update(keeping: selected?.id) } }
    }
    /// When each note has a reminder, by the name of its file.
    @Published var reminders: [String: Date] = [:] {
        didSet { if isAboutNotes { update(keeping: selected?.id) } }
    }
    /// What is playing, shown when the user writes the word for it.
    var player = NowPlayingCenter.State.reading {
        // The choice stays where the user moved it, and is otherwise on what is playing.
        didSet { if isAboutMusic, player != oldValue { update(keeping: hasMoved ? selected?.id : nil) } }
    }
    /// The one that can be put back.
    var removedNote: QuickNote? {
        didSet { if isAboutNotes { update(keeping: selected?.id) } }
    }
    var notesFolder: URL?
    var readNotes: () -> Void = {}
    var applications: [InstalledApplication] {
        // Return must keep opening what the user is looking at.
        didSet { if fileQuery == nil { update(keeping: selected?.id) } }
    }

    init(
        engine: SearchEngine,
        applications: [InstalledApplication],
        shortcuts: [ShortcutDefinition] = [],
        options: SearchOptions = SearchOptions(),
        scale: CapsuleScale = CapsuleScale(),
        files: FileIndex = FileIndex(),
        mac: MacControl = .mac,
        uses: [String: Double] = [:]
    ) {
        self.engine = engine
        self.applications = applications
        self.shortcuts = shortcuts
        self.options = options
        self.scale = scale
        self.files = files
        self.mac = mac
        self.uses = uses
    }

    deinit {
        fileSearch?.cancel()
        fileReading?.cancel()
    }

    var selected: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    var size: CGSize { Self.size(rows: rows, scale: scale) }
    var largestSize: CGSize { Self.size(rows: Self.mostRows, scale: scale) }
    /// For a note, or the preview of a file.
    var expandedSize: CGSize { CGSize(width: scale(620), height: scale(500)) }

    var selectionShowsInFinder: Bool { isCommandDown && selected?.isInFinder == true }

    /// The name of the file to look for, when the search starts with the mark.
    var fileQuery: String? { options.findsFiles ? FileSearch.query(in: query) : nil }

    /// What to remember, empty when there is only the mark of a note.
    private var noteText: String? { options.takesNotes ? QuickNote.text(in: query) : nil }

    var isAboutNotes: Bool { noteText != nil }

    var isAboutMusic: Bool { options.controlsMusic && MusicRequest.matches(query) }

    /// Says a problem without losing what the user wrote.
    func show(_ problem: SearchMessage) {
        results = []
        message = problem
        fitRows()
    }

    var isLookingForFiles: Bool { isReadingFiles || fileSearch != nil }

    func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        hasMoved = true
        confirming = nil
        selection = (selection + offset + results.count) % results.count
        // The other files can be looked at without going back.
        if preview != nil, case .file(let file) = selected { preview = file }
    }

    /// Whether the command can start. What cannot be undone asks first, and the answer has to come a moment later:
    /// a double click is not one.
    func confirms(_ command: MacCommand) -> Bool {
        guard command == .emptyTrash else { return true }
        guard confirming == command else {
            confirming = command
            askedAt = Date()
            return false
        }
        return Date().timeIntervalSince(askedAt) > 0.6
    }

    func show(_ file: FoundFile) {
        selection = results.firstIndex(of: .file(file)) ?? selection
        preview = file
    }

    func closePreview() {
        preview = nil
    }

    var isExpanded: Bool { openNote != nil || preview != nil }

    // MARK: Files

    private func startFileSearch(_ name: String) {
        lookForFiles()
        // Until the new results arrive, Return must not open a file that no longer matches.
        show(files: results.compactMap { result in
            guard case .file(let file) = result, FileSearch.matches(file, query: name) else { return nil }
            return file
        })
        // The folder may have changed since the capsule was last open.
        if fileReading == nil { fileReading = Task { [weak self] in await self?.readFilesAgain() } }
    }

    func readFilesAgain() async {
        isReadingFiles = true
        await files.refresh { [weak self] in
            Task { @MainActor in self?.lookForFiles() }
        }
        isReadingFiles = false
        lookForFiles()
        await fileSearch?.value
    }

    private func lookForFiles() {
        fileSearch?.cancel()
        guard let name = fileQuery else { return }
        fileSearch = Task { [weak self, files] in
            let found = await files.find(name)
            guard !Task.isCancelled, let self else { return }
            fileSearch = nil
            show(files: found)
        }
    }

    private func show(files: [FoundFile]) {
        let chosen = hasMoved ? selected?.id : nil
        results = files.map(SearchResult.file)
        selection = results.firstIndex { $0.id == chosen } ?? 0
        if !files.isEmpty {
            message = nil
        } else if fileQuery?.isEmpty != false {
            message = .writeName
        } else {
            message = isLookingForFiles ? .reading : .nothingFound
        }
        // The results still to come would change the height a second time for the same letter.
        if fileSearch == nil || rows == 0 { fitRows() }
    }

    // MARK: Shortcuts, apps, calculations, and the web

    private func update(keeping id: String?) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let web = engine.url(for: text).map { SearchResult.web(text: text, url: $0) }
        if text == Self.guideMark {
            results = GuideItem.all(options, engine: engine).map(SearchResult.guide)
        } else if let noteText {
            results = noteResults(for: noteText)
        } else if isAboutMusic {
            // Until it is known, Return must not open something else. The capsule keeps its height meanwhile.
            guard player != .reading else {
                results = []
                return message = nil
            }
            results = launchable(text) + [web].compactMap { $0 }
            if case .item(let item) = player { results.insert(.music(item), at: 0) }
        } else if let site = site(for: text) {
            // The user said where to search: only the ordinary search is left as an alternative.
            results = [site, web].compactMap { $0 }
        } else if options.startsTimers, let request = TimerRequest(text) {
            results = results(for: request) + launchable(text) + [web].compactMap { $0 }
        } else if options.controlsMac, let request = MacRequest(text) {
            results = request == .everything
                ? launchable(text) + results(for: request) + [web].compactMap { $0 }
                : results(for: request) + launchable(text) + [web].compactMap { $0 }
        } else {
            // After what has the same name: some apps are called like their site.
            let address = webAddress(in: text).map { SearchResult.address(text: text, url: $0) }
            results = [result(of: text)].compactMap { $0 } + launchable(text) + [address, web].compactMap { $0 }
        }
        message = switch player {
        case .nothing where isAboutMusic: .nothingPlaying
        case .unreadable where isAboutMusic: .musicUnreadable
        default: isAboutNotes && results.isEmpty ? .writeNote : missing(for: text)
        }
        selection = results.firstIndex { $0.id == id } ?? 0
        fitRows()
    }

    private func site(for text: String) -> SearchResult? {
        for keyword in options.keywords {
            guard let search = keyword.search(in: text), let url = keyword.url(for: search) else { continue }
            return .site(text: search, keyword: keyword, url: url)
        }
        return nil
    }

    private func launchable(_ text: String) -> [SearchResult] {
        matchingShortcutsAndApplications(shortcuts, applications, query: text, uses: uses)
    }

    /// An open app that is not found leaves an ordinary search.
    private func results(for request: MacRequest) -> [SearchResult] {
        switch request {
        case .quit(let name):
            let open = mac.openApplications(applications)
            guard !name.isEmpty else { return open.map(SearchResult.quit) }
            return open.enumerated()
                .compactMap { offset, application in
                    launchRank(of: [application.name] + application.otherNames, for: name).map { (rank: $0, offset: offset, application: application) }
                }
                .sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }
                .map { .quit($0.application) }
        case .command(let command): return [.command(command)]
        case .status(let kind): return mac.status(kind).map(SearchResult.status)
        case .everything:
            // First what changes nothing: "mac" is also the start of a search.
            let commands = MacCommand.allCases.filter { $0 != (mac.isDark() ? .dark : .light) }
            return MacStatusKind.allCases.flatMap(mac.status).map(SearchResult.status) + commands.map(SearchResult.command)
        }
    }

    /// What this Mac does not have, when the user asks how it is.
    private func missing(for text: String) -> SearchMessage? {
        guard options.controlsMac, case .status(let kind) = MacRequest(text),
              !results.contains(where: { if case .status = $0 { true } else { false } }) else { return nil }
        return switch kind {
        case .battery: .noBattery
        case .address: .noNetwork
        case .disk: nil
        }
    }

    /// A new timer comes first when its duration is known, otherwise after the ones that are running.
    private func results(for request: TimerRequest) -> [SearchResult] {
        if request.keepsAwake {
            let running = timers.filter(\.isAwake).map(SearchResult.timer)
            guard let duration = request.duration else { return running + Self.usualAwakeDurations.map(SearchResult.keepAwake) }
            return [.keepAwake(duration)] + running
        }
        let running = timers.map(SearchResult.timer)
        guard let duration = request.duration else {
            return running + Self.usualDurations.map { .startTimer(duration: $0, name: request.name) }
        }
        return [.startTimer(duration: duration, name: request.name)] + running
    }

    /// A new note, with its reminder and the notes that have the same words, or the last notes.
    private func noteResults(for text: String) -> [SearchResult] {
        guard text.isEmpty else {
            let words = Self.plain(text).split(separator: " ")
            let similar = notes.filter { note in
                let note = Self.plain(note.text)
                return words.allSatisfy { note.contains($0) }
            }
            var new = [SearchResult.newNote(text)]
            // Who writes the hour wants to be reminded. A day alone can also be part of the note.
            if let request = ReminderRequest(text) { new.insert(.newReminder(text, request), at: request.hasTime ? 0 : 1) }
            return new + similar.prefix(Self.mostNotes).map(result)
        }
        let removed = removedNote.map { [SearchResult.restoreNote($0)] } ?? []
        guard !notes.isEmpty, let notesFolder else { return removed }
        // What is about to ring, then the last ones.
        let waiting = notes.filter { reminders[$0.name] != nil }.sorted { reminders[$0.name]! < reminders[$1.name]! }
        let others = notes.filter { reminders[$0.name] == nil }
        return (waiting + others).prefix(Self.mostNotes).map(result) + removed + [.notesFolder(notesFolder)]
    }

    private func result(for note: QuickNote) -> SearchResult {
        .note(note, reminder: reminders[note.name])
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private func result(of text: String) -> SearchResult? {
        guard options.calculates else { return nil }
        return Calculation(text).map(SearchResult.calculation) ?? UnitConversion(text).map(SearchResult.conversion)
    }

    private func fitRows() {
        rows = min(results.map(\.height).reduce(message == nil ? 0 : 1, +), Self.mostRows)
    }

    private static func size(rows: Int, scale: CapsuleScale) -> CGSize {
        let list = rows == 0 ? 0 : CGFloat(rows) * scale(rowHeight) + scale(listInset)
        return CGSize(width: scale(FloatingSearchField.capsuleWidth), height: scale(CapsuleStyle.height) + list)
    }
}

/// The five shortcuts and apps that match best, in one list. A shortcut that only opens a listed app would
/// say the same thing twice, and the search does not offer itself. `uses` says how much each result is opened.
@MainActor
func matchingShortcutsAndApplications(
    _ shortcuts: [ShortcutDefinition], _ applications: [InstalledApplication], query: String, uses: [String: Double] = [:]
) -> [SearchResult] {
    let applications = matchingApplications(applications, query: query, uses: uses)
    let paths = Set(applications.map(\.url.path))
    var found: [(order: (Int, Double, Int), result: SearchResult)] = []
    func add(_ result: SearchResult, names: [String]) {
        guard let rank = launchRank(of: names, for: query) else { return }
        found.append((launchOrder(rank: rank, uses: uses[result.id]), result))
    }
    for shortcut in shortcuts where shortcut.action != .searchWeb {
        if case .openApplication(let path) = shortcut.action, paths.contains(path) { continue }
        add(.shortcut(shortcut), names: [shortcut.name])
    }
    for application in applications { add(.application(application), names: [application.name] + application.otherNames) }
    return found.enumerated()
        .sorted { $0.element.order == $1.element.order ? $0.offset < $1.offset : $0.element.order < $1.element.order }
        .prefix(5)
        .map(\.element.result)
}

/// Opens a capsule at the pointer that finds the shortcuts, apps, and files of the user, calculates, and
/// searches the web, then hands over what to run or open.
@MainActor
final class WebSearchCoordinator {
    private let presenter: FloatingCapsulePresenter
    private let engine: @MainActor () -> SearchEngine
    private let options: @MainActor () -> SearchOptions
    private let size: @MainActor () -> CGFloat
    private let copy: @MainActor (String) -> Void
    private let showInFinder: @MainActor (URL) -> Void
    private let timers: TimerCenter
    private let notes: NoteBook
    private let music: NowPlayingCenter
    private let mac: MacControl
    private let catalog: ApplicationCatalog
    /// Without one the search does not learn what the user opens.
    private let history: LaunchHistory?
    /// To turn on something that the guide shows.
    var openSettings: @MainActor () -> Void = {}
    /// Told what to say when the Mac does not do what it was asked, after the capsule is closed.
    var onProblem: @MainActor (String) -> Void = { _ in }
    private let files: FileIndex
    private var updates: Set<AnyCancellable> = []
    private var removedReminders: [String: RunningTimer] = [:]
    /// What is in the open capsule.
    private weak var model: WebSearchModel?

    init(
        pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation },
        engine: @escaping @MainActor () -> SearchEngine = { SearchEngine.value(from: .standard) },
        options: @escaping @MainActor () -> SearchOptions = { SearchOptions.value(from: .standard) },
        size: @escaping @MainActor () -> CGFloat = { CapsuleSizePreference.value(from: .standard) },
        copy: @escaping @MainActor (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        },
        showInFinder: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
        timers: TimerCenter,
        notes: NoteBook,
        catalog: ApplicationCatalog,
        files: FileIndex = FileIndex(),
        music: NowPlayingCenter? = nil,
        mac: MacControl = .mac,
        history: LaunchHistory? = nil
    ) {
        presenter = FloatingCapsulePresenter(pointerLocation: pointerLocation)
        self.engine = engine
        self.options = options
        self.size = size
        self.copy = copy
        self.showInFinder = showInFinder
        self.timers = timers
        self.notes = notes
        self.catalog = catalog
        self.files = files
        self.music = music ?? NowPlayingCenter()
        self.mac = mac
        self.history = history
    }

    /// Something to show at once, also when it is off in the search.
    enum Start { case music }

    /// `text` is already written in the field when the capsule opens.
    func toggle(
        text: String = "",
        showing start: Start? = nil,
        shortcuts: [ShortcutDefinition] = [],
        onRun: @escaping @MainActor (UUID) -> Void = { _ in },
        onOpen: @escaping @MainActor (URL) -> Void
    ) {
        guard !presenter.isOpen else {
            // An open note stays there while the user looks at another app, and comes back to write in it.
            if model?.openNote != nil, !presenter.hasKeyboard { presenter.takeKeyboard() } else { close() }
            return
        }
        var options = options()
        if start == .music { options.controlsMusic = true }
        let model = WebSearchModel(
            engine: engine(), applications: catalog.applications, shortcuts: shortcuts, options: options,
            scale: presenter.scale(chosen: size(), fitting: WebSearchModel.largestSize), files: files, mac: mac,
            uses: history?.scores() ?? [:]
        )
        self.model = model
        model.timers = timers.timers.countdowns
        model.reminders = timers.timers.reminders
        model.notesFolder = notes.url
        model.readNotes = { [notes, weak model] in
            notes.read()
            model?.showNotes(of: notes)
        }
        model.query = start == .music ? tr("musica") : text
        music.stop()
        updates = [
            catalog.$applications.dropFirst().sink { [weak model] in model?.applications = $0 },
            timers.$timers.dropFirst().sink { [weak model] in
                model?.timers = $0.countdowns
                model?.reminders = $0.reminders
            },
            music.$state.sink { [weak model] in model?.player = $0 },
            // Only for who asks: from the first letters, so it is there at the last one.
            model.$query.map { options.controlsMusic && MusicRequest.isStarting($0) }.removeDuplicates()
                .sink { [weak self] isAsked in
                    guard let self else { return }
                    isAsked ? music.start { [weak self] in self?.presenter.isOpen == true } : music.stop()
                }
        ]
        let open: @MainActor (SearchResult, NSEvent.ModifierFlags) -> Void = { [weak self] result, modifiers in
            guard let self else { return }
            switch result {
            case .guide(let item):
                guard let text = item.text else {
                    close()
                    return openSettings()
                }
                model.query = text
                return presenter.focusField()
            case .newNote(let text):
                guard notes.add(text) != nil else { return model.show(.noteNotSaved) }
            case .newReminder(let text, let request):
                guard let note = notes.add(text) else { return model.show(.noteNotSaved) }
                timers.remind(request.title, at: request.date, note: note.name)
            case .restoreNote:
                return change(notes, in: model) { [self] in
                    let name = notes.lastRemoved?.name
                    guard notes.restore() else { return false }
                    if let reminder = name.flatMap({ removedReminders.removeValue(forKey: $0) }) { timers.putBack(reminder) }
                    return true
                }
            // A folder has nothing to look at: it opens in the Finder.
            case .file(let file) where !modifiers.contains(.command) && !file.isFolder:
                return model.show(file)
            case .music where !modifiers.contains(.command):
                return music.toggle()
            case .note(let note, _) where !modifiers.contains(.command):
                model.openNote = NoteEditorModel(note: notes.current(note) ?? note, notes: notes)
                return
            case .command(let command):
                guard model.confirms(command) else { return }
            default: break
            }
            // A shortcut may open another capsule, which needs the keyboard.
            close()
            switch result {
            case .calculation(let calculation): copy(calculation.copied())
            case .conversion(let conversion): copy(conversion.copied())
            case .startTimer(let duration, let name): timers.start(duration: duration, name: name)
            case .keepAwake(let duration): timers.keepAwake(for: duration)
            case .note(let note, _): copy(note.text.trimmingCharacters(in: .newlines))
            case .shortcut(let shortcut):
                history?.add(result.id)
                onRun(shortcut.id)
            case .music(let item): item.applicationURL.map(onOpen)
            case .quit(let application): if !mac.quit(application) { onProblem(tr("Non riesco a chiudere \(application.name).")) }
            case .command(let command): mac.run(command) { [weak self] in self?.onProblem($0) }
            case .status(.address(let address, _)): copy(address)
            // Return on a running timer only closes the capsule: removing it by mistake would be easy.
            case .guide, .timer, .newNote, .newReminder, .restoreNote, .notesFolder, .site, .application, .status, .file, .address, .web: break
            }
            guard let url = result.url else { return }
            if modifiers.contains(.command), result.isInFinder { return showInFinder(url) }
            if case .application = result { history?.add(result.id) }
            onOpen(url)
        }
        let openOutside: @MainActor (FoundFile) -> Void = { [weak self] file in
            self?.close()
            onOpen(file.url)
        }
        let remove: @MainActor (SearchResult) -> Void = { [weak self, timers, notes] result in
            switch result {
            case .timer(let timer): timers.remove(timer.id)
            case .note(let note, _):
                self?.change(notes, in: model) {
                    guard notes.remove(note) else { return false }
                    self?.takeReminder(of: note)
                    return true
                }
            default: break
            }
        }
        presenter.show(
            size: model.largestSize,
            expandedSize: model.options.takesNotes || model.options.findsFiles ? model.expandedSize : .zero,
            isPinned: { model.openNote != nil },
            onKeyDown: { [weak self] event in
                guard model.openNote == nil else {
                    // The keys of the list do nothing here: the note has its own.
                    guard event.keyCode == 53 else { return false }
                    self?.leaveNote()
                    return true
                }
                if recordedHotKey(from: event) == model.options.openFileHotKey {
                    guard case .file(let file) = model.selected else { return false }
                    openOutside(file)
                    return true
                }
                switch event.keyCode {
                case 53 where model.preview != nil:
                    self?.leavePreview()
                case 49 where model.preview != nil, 116 where model.preview != nil, 121 where model.preview != nil:
                    // Space and Page Down go on, Shift-Space and Page Up go back.
                    self?.presenter.scrollPage(isUp: event.keyCode == 116 || event.modifierFlags.contains(.shift))
                case 51 where event.modifierFlags.contains(.command):
                    guard let result = model.selected, result.isRemovable else { return false }
                    remove(result)
                case 123 where model.selected?.isMusic == true, 124 where model.selected?.isMusic == true:
                    guard let self, event.modifierFlags.isDisjoint(with: [.shift, .option, .control]) else { return false }
                    let isNext = event.keyCode == 124
                    if event.modifierFlags.contains(.command) { music.skip(by: isNext ? 10 : -10) } else { music.go(to: isNext ? .next : .previous) }
                case 125: model.moveSelection(by: 1)
                case 126: model.moveSelection(by: -1)
                // Pressed twice by mistake, it must not open what the user is only looking at.
                case 36 where model.preview != nil && !event.modifierFlags.contains(.command): break
                case 76 where model.preview != nil && !event.modifierFlags.contains(.command): break
                // Held down, it is not an answer either.
                case 36 where event.isARepeat && model.confirming != nil, 76 where event.isARepeat && model.confirming != nil: break
                case 36, 76: if let result = model.selected { open(result, event.modifierFlags) }
                default: return false
                }
                return true
            },
            onModifiersChange: { model.isCommandDown = $0.contains(.command) },
            onBecomeKey: { model.openNote?.readAgain() },
            content: { places in
                WebSearchView(
                    model: model, places: places, remove: remove, leaveNote: { [weak self] in self?.leaveNote() },
                    removeReminder: { [timers] in timers.takeReminder(of: $0.name) },
                    exportNote: { [weak self] in self?.exportNote() },
                    leavePreview: { [weak self] in self?.leavePreview() },
                    openOutside: openOutside, go: { [music] in music.go(to: $0) }
                ) {
                    open($0, NSEvent.modifierFlags)
                }
            }
        )
    }

    private func leavePreview() {
        guard model?.preview != nil else { return }
        model?.closePreview()
        presenter.focusField()
    }

    /// Asks where to put the note as a PDF, then shows it in the Finder.
    private func exportNote() {
        guard let note = model?.openNote else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = note.title.replacingOccurrences(of: "/", with: "-") + ".pdf"
        // Above the capsule, which stays open.
        panel.level = .modalPanel
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.begin { [weak self, notes, showInFinder] answer in
            MainActor.assumeIsolated {
                guard answer == .OK, let url = panel.url else { return }
                do {
                    try NotePDF.write(note.text, pictures: notes, to: url)
                    showInFinder(url)
                } catch {
                    note.showExportProblem()
                }
                self?.presenter.takeKeyboard()
            }
        }
    }

    /// Goes back to the list, which is as it was before.
    private func leaveNote() {
        guard let model, let note = model.openNote, note.leave() else { return }
        if notes.current(note.note) == nil { takeReminder(of: note.note) }
        model.openNote = nil
        notes.read()
        model.showNotes(of: notes)
        presenter.focusField()
    }

    func close() {
        if let note = model?.openNote {
            guard note.leave() else { return }
            model?.openNote = nil
        }
        presenter.close()
    }

    /// The reminder of a note goes and comes back with it.
    private func takeReminder(of note: QuickNote) {
        removedReminders[note.name] = timers.takeReminder(of: note.name)
    }

    /// To call before the app quits.
    func saveNote() {
        model?.openNote?.save()
    }

    private func change(_ notes: NoteBook, in model: WebSearchModel, _ action: () -> Bool) {
        let isDone = action()
        model.showNotes(of: notes)
        if !isDone { model.show(.noteNotSaved) }
    }
}

private extension WebSearchModel {
    func showNotes(of book: NoteBook) {
        notes = book.notes
        removedNote = book.lastRemoved
    }
}

struct WebSearchView: View {
    @ObservedObject var model: WebSearchModel
    var places = CapsulePlaces()
    var remove: (SearchResult) -> Void = { _ in }
    var leaveNote: () -> Void = {}
    var removeReminder: (QuickNote) -> Void = { _ in }
    var exportNote: () -> Void = {}
    var leavePreview: () -> Void = {}
    var openOutside: (FoundFile) -> Void = { _ in }
    var go: (NowPlayingCenter.Direction) -> Void = { _ in }
    let open: (SearchResult) -> Void

    private var scale: CapsuleScale { model.scale }
    /// Lines up the field with the icons of the results.
    private var leadingInset: CGFloat { scale(WebSearchModel.listInset) + scale(SearchResultRow.inset) }

    var body: some View {
        Group {
            // Each part has its own size from the start: the glass around it is what grows.
            if let note = model.openNote {
                NoteEditorView(
                    model: note, reminder: model.reminders[note.note.name], leadingInset: leadingInset,
                    back: leaveNote, removeReminder: { removeReminder(note.note) }, export: exportNote
                )
                    .frame(width: places.expandedSize.width, height: places.expandedSize.height)
            } else if let file = model.preview {
                FilePreviewView(
                    file: file, openKeys: model.options.openFileHotKey.displayText, leadingInset: leadingInset,
                    back: leavePreview, open: { openOutside(file) }
                )
                    .frame(width: places.expandedSize.width, height: places.expandedSize.height)
            } else {
                search.frame(width: model.size.width)
            }
        }
        .modifier(FloatingSearchSurface(
            size: model.isExpanded ? places.expandedSize : model.size,
            place: model.isExpanded ? places.expanded : places.normal,
            isExpanded: model.isExpanded
        ))
        .environment(\.capsuleScale, scale)
    }

    private var search: some View {
        VStack(spacing: 0) {
            field
            if let message = model.message {
                Text(message.text)
                    .font(.system(size: scale.font(13)))
                    .foregroundStyle(CapsuleStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: scale(WebSearchModel.rowHeight), alignment: .leading)
                    .padding(.leading, leadingInset + scale(CapsuleStyle.controlSize) + scale(10))
            }
            ScrollViewReader { list in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                            if case .music(let item) = result {
                                MusicRow(
                                    item: item, isSelected: index == model.selection, isCommandDown: model.isCommandDown,
                                    toggle: { open(result) }, go: go
                                )
                            } else {
                                SearchResultRow(
                                    result: result,
                                    engine: model.engine,
                                    isSelected: index == model.selection,
                                    isCommandDown: model.isCommandDown,
                                    isAsking: model.confirming.map { result == .command($0) } == true,
                                    remove: { remove(result) }
                                ) {
                                    open(result)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, scale(WebSearchModel.listInset))
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .padding(.bottom, model.results.isEmpty ? 0 : scale(WebSearchModel.listInset))
                .onChange(of: model.selected?.id) { _, id in
                    if let id { list.scrollTo(id) }
                }
            }
        }
    }

    private var field: some View {
        FloatingSearchField(
            label: tr("Cerca app o sul web"),
            placeholder: tr("Cerca, o scrivi ? per la guida"),
            systemImage: model.isAboutMusic ? "music.note" : model.isAboutNotes ? "square.and.pencil" : model.fileQuery == nil ? "magnifyingglass" : "folder",
            color: model.isAboutMusic ? .leaf : model.isAboutNotes || model.fileQuery != nil ? .sun : .pink,
            text: $model.query
        )
        .padding(.leading, leadingInset)
        .padding(.trailing, scale(14))
        .frame(height: scale(CapsuleStyle.height))
    }
}

private struct SearchResultRow: View {
    static let inset: CGFloat = 6

    @Environment(\.capsuleScale) private var scale
    let result: SearchResult
    let engine: SearchEngine
    let isSelected: Bool
    let isCommandDown: Bool
    /// Waits for a second Return.
    let isAsking: Bool
    let remove: () -> Void
    let open: () -> Void
    // The pointer only highlights: the capsule opens under it, so it must not change what Return opens.
    @StateObject private var hover = CapsuleHover()

    private var fillOpacity: Double {
        isSelected ? CapsuleStyle.hoverFillOpacity : hover.isInside ? CapsuleStyle.fillOpacity : 0
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: scale(10)) {
                switch result {
                case .guide(let item):
                    CapsuleChip(systemImage: item.systemImage, color: item.color, isSelected: isSelected)
                    CapsuleLabel(title: item.example, detail: item.detail)
                case .site(let text, let keyword, _):
                    CapsuleChip(systemImage: "magnifyingglass", color: .pink, isSelected: isSelected)
                    CapsuleLabel(title: text)
                    kind(tr("Cerca su \(keyword.title)"))
                case .calculation(let calculation):
                    CapsuleChip(systemImage: "equal", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: calculation.formatted())
                    kind(copyLabel(calculation.angle))
                case .conversion(let conversion):
                    CapsuleChip(systemImage: "equal", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: conversion.formatted())
                    kind(tr("Copia risultato"))
                case .startTimer(let duration, let name):
                    CapsuleChip(systemImage: "timer", color: .coral, isSelected: isSelected)
                    CapsuleLabel(title: [TimerRequest.written(duration), name].filter { !$0.isEmpty }.joined(separator: " · "))
                    kind(tr("Avvia timer"))
                case .keepAwake(let duration):
                    CapsuleChip(systemImage: "cup.and.saucer.fill", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: TimerRequest.written(duration))
                    kind(tr("Tieni sveglio il Mac"))
                case .timer(let timer):
                    TimerRing(timer: timer, isSelected: isSelected)
                    CapsuleLabel(title: timer.title)
                    if isSelected { kind("⌘⌫") }
                    TimeLeft(timer: timer)
                    // The button to remove it goes here, over this one.
                    Color.clear.frame(width: scale(24), height: 1)
                // It has a row of its own.
                case .music: EmptyView()
                case .newNote(let text):
                    CapsuleChip(systemImage: "square.and.pencil", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: text)
                    kind(tr("Aggiungi agli appunti"))
                case .newReminder(_, let request):
                    CapsuleChip(systemImage: "bell.fill", color: .coral, isSelected: isSelected)
                    CapsuleLabel(title: request.title, detail: shortDate(request.date))
                    kind(tr("Ricordamelo"))
                case .note(let note, let reminder):
                    CapsuleChip(systemImage: reminder == nil ? "note.text" : "bell.fill", color: reminder == nil ? .sun : .coral, isSelected: isSelected)
                    CapsuleLabel(title: note.title, detail: reminder.map(shortDate) ?? note.detail)
                    if isSelected || isCommandUsed { kind(isCommandUsed ? tr("Copia") : tr("Apri")) }
                    Color.clear.frame(width: scale(24), height: 1)
                case .restoreNote(let note):
                    CapsuleChip(systemImage: "arrow.uturn.backward", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: note.title)
                    kind(tr("Tolto: rimettilo"))
                case .notesFolder:
                    CapsuleChip(systemImage: "folder", color: .sun, isSelected: isSelected)
                    CapsuleLabel(title: tr("Tutti gli appunti"))
                    kind(tr("Mostra nel Finder"))
                case .shortcut(let shortcut):
                    CapsuleChip(
                        systemImage: ShortcutActionChoice(shortcut.action).systemImage,
                        color: ShortcutActionChoice(shortcut.action).color,
                        isSelected: isSelected
                    )
                    CapsuleLabel(title: shortcut.name)
                    CapsuleKeys(text: shortcut.hotKey.displayText)
                        .accessibilityLabel(tr("Hotkey \(shortcut.hotKey.displayText)"))
                case .application(let application):
                    icon(NSWorkspace.shared.icon(forFile: application.url.path))
                    CapsuleLabel(title: application.name)
                    kind(isCommandUsed ? tr("Mostra nel Finder") : tr("App"))
                case .quit(let application):
                    if let url = application.url {
                        icon(NSWorkspace.shared.icon(forFile: url.path))
                    } else {
                        CapsuleChip(systemImage: "xmark", color: .coral, isSelected: isSelected)
                    }
                    CapsuleLabel(title: application.name)
                    kind(tr("Chiudi app"))
                case .command(let command):
                    CapsuleChip(systemImage: isAsking ? "exclamationmark" : command.systemImage, color: isAsking ? .coral : .sky, isSelected: isSelected)
                    CapsuleLabel(title: isAsking ? tr("Eliminare tutto per sempre?") : command.title)
                    if isAsking { kind(tr("Invio conferma")) }
                case .status(let status):
                    CapsuleChip(systemImage: status.systemImage, color: .sky, isSelected: isSelected)
                    CapsuleLabel(title: status.title, detail: status.detail)
                    kind(result.url == nil ? tr("Copia") : tr("Impostazioni"))
                case .file(let file):
                    icon(file.icon)
                    // The folder tells apart files with the same name. Its end says more than its start.
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name)
                            .font(.system(size: scale.font(13), weight: .medium))
                            .foregroundStyle(.white)
                            .truncationMode(.middle)
                        Text(file.folder == FileIndex.homeName ? tr("Cartella utente") : file.folder)
                            .font(.system(size: scale.font(11)))
                            .foregroundStyle(CapsuleStyle.secondaryText)
                            .truncationMode(.head)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if isCommandUsed { kind(tr("Mostra nel Finder")) }
                case .address(let text, _):
                    CapsuleChip(systemImage: "link", color: .sky, isSelected: isSelected)
                    CapsuleLabel(title: text)
                    kind(tr("Apri sito"))
                case .web(let text, _):
                    CapsuleChip(systemImage: "globe", color: .sky, isSelected: isSelected)
                    CapsuleLabel(title: text)
                    kind(tr("Cerca su \(engine.title)"))
                }
            }
            .padding(.leading, scale(Self.inset))
            .padding(.trailing, scale(12))
            .frame(height: scale(WebSearchModel.rowHeight))
            .background(.white.opacity(fillOpacity), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if let removal {
                roundButton("xmark", help: removal.help, label: removal.label, action: remove)
            }
        }
        .onHover { hover.isInside = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func roundButton(_ systemImage: String, help: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: scale.font(10), weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
                .frame(width: scale(24), height: scale(24))
                .background(.white.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, scale(10))
        .help(help)
        .accessibilityLabel(label)
    }

    private var removal: (help: String, label: String)? {
        switch result {
        case .timer(let timer): (tr("Togli il timer ⌘⌫"), tr("Togli \(timer.title)"))
        case .note(let note, _): (tr("Togli l’appunto ⌘⌫"), tr("Togli \(note.title)"))
        default: nil
        }
    }

    /// The row that Return opens, or the one under the pointer, says what ⌘ changes.
    private var isCommandUsed: Bool { isCommandDown && (isSelected || hover.isInside) }

    private func icon(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .frame(width: scale(CapsuleStyle.controlSize), height: scale(CapsuleStyle.controlSize))
            .accessibilityHidden(true)
    }

    private func copyLabel(_ angle: Calculation.Angle?) -> String {
        switch angle {
        case .degrees: tr("Copia · in gradi")
        case .radians: tr("Copia · in radianti")
        case nil: tr("Copia risultato")
        }
    }

    private func kind(_ text: String) -> some View {
        Text(text)
            .font(.system(size: scale.font(11)))
            .foregroundStyle(CapsuleStyle.secondaryText)
            .fixedSize()
    }
}

private extension MacCommand {
    var title: String {
        switch self {
        case .lock: tr("Blocca lo schermo")
        case .sleep: tr("Metti il Mac in stop")
        case .dark: tr("Passa al tema scuro")
        case .light: tr("Passa al tema chiaro")
        case .emptyTrash: tr("Svuota il cestino")
        }
    }

    var systemImage: String {
        switch self {
        case .lock: "lock.fill"
        case .sleep: "powersleep"
        case .dark: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .emptyTrash: "trash.fill"
        }
    }
}

private extension MacStatus {
    var systemImage: String {
        switch self {
        case .battery(_, .charging): "battery.100percent.bolt"
        case .battery(let level, _): "battery.\([0, 25, 50, 75, 100].min { abs($0 - level) < abs($1 - level) } ?? 100)percent"
        case .disk: "internaldrive.fill"
        case .address: "network"
        }
    }
}

private extension NowPlaying {
    @MainActor
    var applicationURL: URL? {
        bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }
}

/// What is playing, as tall as two results: Return pauses it, and the buttons say what the arrows do.
private struct MusicRow: View {
    @Environment(\.capsuleScale) private var scale
    let item: NowPlaying
    let isSelected: Bool
    let isCommandDown: Bool
    let toggle: () -> Void
    let go: (NowPlayingCenter.Direction) -> Void

    var body: some View {
        VStack(spacing: scale(7)) {
            HStack(spacing: scale(10)) {
                if let url = item.applicationURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: scale(34), height: scale(34))
                        .accessibilityHidden(true)
                } else {
                    CapsuleChip(systemImage: "music.note", color: .leaf, isSelected: isSelected)
                }
                CapsuleLabel(title: item.title, detail: isCommandDown && isSelected ? tr("Apri \(item.application)") : item.detail)
                HStack(spacing: scale(5)) {
                    button("backward.fill", size: 24, help: tr("Precedente") + " ←", label: tr("Precedente")) { go(.previous) }
                    button(item.isPlaying ? "pause.fill" : "play.fill", size: 32, help: name + " ↩", label: name, action: toggle)
                    button("forward.fill", size: 24, help: tr("Successivo") + " →", label: tr("Successivo")) { go(.next) }
                }
            }
            if let duration = item.duration { progress(of: duration) }
        }
        .padding(.leading, scale(8))
        .padding(.trailing, scale(12))
        .frame(height: scale(WebSearchModel.rowHeight) * 2)
        .background(.white.opacity(isSelected ? CapsuleStyle.hoverFillOpacity : 0), in: shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var name: String { item.isPlaying ? tr("Pausa") : tr("Riprendi") }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: scale(20), style: .continuous) }

    private func progress(of duration: TimeInterval) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = item.position(at: context.date) ?? 0
            HStack(spacing: scale(8)) {
                time(position)
                GeometryReader { area in
                    Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: area.size.width * position / duration)
                    }
                }
                .frame(height: scale(4))
                time(duration)
            }
        }
        .accessibilityHidden(true)
    }

    private func time(_ seconds: TimeInterval) -> some View {
        Text(TimerRequest.countdown(seconds.rounded(.down)))
            .font(.system(size: scale.font(10), weight: .medium).monospacedDigit())
            .foregroundStyle(CapsuleStyle.secondaryText)
            .fixedSize()
    }

    private func button(_ systemImage: String, size: CGFloat, help: String, label: String, action: @escaping () -> Void) -> some View {
        let isMain = size > 24
        return Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: scale.font(isMain ? 13 : 10), weight: .bold))
                .foregroundStyle(isMain ? CapsuleStyle.onWhite : .white.opacity(0.86))
                .frame(width: scale(size), height: scale(size))
                .background(.white.opacity(isMain ? 1 : 0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// The icon of a running timer, in a ring that empties with it.
private struct TimerRing: View {
    @Environment(\.capsuleScale) private var scale
    @AppStorage(AppLook.key) private var look = AppLook.initial
    let timer: RunningTimer
    let isSelected: Bool

    var body: some View {
        TimelineView(.periodic(from: timer.end.addingTimeInterval(-timer.duration), by: 1)) { context in
            let left = timer.fractionLeft(at: context.date)
            Image(systemName: timer.isAwake ? "cup.and.saucer.fill" : "hourglass")
                .font(.system(size: scale.font(11), weight: .semibold))
                .foregroundStyle(isSelected ? CapsuleStyle.onWhite : .white.opacity(0.9))
                .frame(width: scale(CapsuleStyle.controlSize), height: scale(CapsuleStyle.controlSize))
                .background(.white.opacity(isSelected ? 1 : 0.1), in: Circle())
                .overlay {
                    Circle()
                        .inset(by: scale(1.5))
                        .trim(from: 0, to: left)
                        .stroke(ring, style: StrokeStyle(lineWidth: scale(3), lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(Motion.isOn ? .linear(duration: 1) : nil, value: left)
                }
        }
        .accessibilityHidden(true)
    }

    private var ring: Color {
        look != .dark ? (timer.isAwake ? CapsuleColor.sun : .coral).color : isSelected ? .black.opacity(0.5) : .white
    }
}

/// The time left of a timer, counting down.
struct TimeLeft: View {
    @Environment(\.capsuleScale) private var scale
    let timer: RunningTimer

    var body: some View {
        // Beats when the seconds of this timer change.
        TimelineView(.periodic(from: timer.end.addingTimeInterval(-timer.duration), by: 1)) { context in
            Text(TimerRequest.countdown(timer.remaining(at: context.date)))
                .font(.system(size: scale.font(13), weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize()
        }
    }
}
