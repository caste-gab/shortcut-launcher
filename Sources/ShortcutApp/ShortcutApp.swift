import AppKit
import Combine
import ServiceManagement
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ShortcutAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = ShortcutAppModel()
    private var mainWindow: MainWindow?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var settingsShortcutMonitor: Any?
    private let introduction = IntroductionCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Before the first check for updates, which leaves a trace.
        let isNew = IntroductionPreference.isNeeded(in: .standard, hasBeenUsed: model.hasBeenUsed)
        configureMainMenu()
        configureStatusItem()
        model.onLanguageChange = { [weak self] in self?.updateLanguage() }
        model.onLookChange = { [weak self] in
            // What is inside the windows changes by itself.
            [self?.mainWindow?.window, self?.settingsWindow].compactMap { $0 }.forEach(CapsuleStyle.apply)
        }
        model.onLaunchFailure = { [weak self] in self?.showMainWindow(nil) }
        model.onIntroduction = { [weak self] in self?.showIntroduction() }
        model.updateNotifications.onOpen = { [weak self] in self?.showUpdates(nil) }
        model.updateNotifications.start()
        model.updater.start()
        model.webSearch.openSettings = { [weak self] in
            self?.model.settingsPage = .search
            self?.showSettings(nil)
        }
        model.webSearch.onProblem = { [weak self] in self?.model.showProblem($0) }
        model.timers.onTick = { [weak self] in self?.showTimeLeft() }
        showTimeLeft()
        settingsShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard settingsShortcutMatches(event) else { return event }
            self?.showSettings(nil)
            return nil
        }
        mainWindow = MainWindow(model: model) { [weak self] in self?.showSettings(nil) }
        if isNew { showIntroduction() } else { showMainWindow(nil) }
    }

    // MARK: Introduction

    private func showIntroduction() {
        introduction.onScreenChange = { [weak self] in
            // From the start, where the screens are now.
            self?.introduction.close()
            self?.showIntroduction()
        }
        let button = statusItem?.button
        guard !introduction.isOpen, model.store != nil, let screen = button?.window?.screen ?? NSScreen.main else { return showMainWindow(nil) }
        mainWindow?.window.orderOut(nil)
        settingsWindow?.orderOut(nil)
        let new = model.beginIntroduction(on: screen.frame.size)
        if let icon = button?.window?.frame, isInSight(icon, on: screen) {
            new.icon = CGPoint(x: icon.midX - screen.frame.minX, y: screen.frame.maxY - icon.midY)
        }
        new.onEnd = { [weak self] in self?.endIntroduction($0) }
        introduction.show(new, on: screen)
    }

    /// Without room in the menu bar, macOS leaves an icon behind the camera or outside the screen.
    private func isInSight(_ icon: CGRect, on screen: NSScreen) -> Bool {
        screen.frame.contains(CGPoint(x: icon.midX, y: icon.midY)) && icon.minX >= screen.auxiliaryTopRightArea?.minX ?? 0
    }

    private func endIntroduction(_ end: Introduction.End) {
        IntroductionPreference.finish(in: .standard)
        introduction.close()
        model.endIntroduction(end)
        if !end.isSkipped {
            // Here it is.
            statusItem?.button?.highlight(true)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.45))
                self?.statusItem?.button?.highlight(false)
            }
        }
        showMainWindow(nil)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshLoginItemStatus()
        model.updateNotifications.refresh()
        model.refreshFileAccess()
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Shortcut Launcher")
        let settingsItem = makeSettingsMenuItem(action: #selector(showSettings(_:)), target: self)
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: tr("Esci da Shortcut Launcher"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApplication.shared
        appMenu.addItem(quitItem)
        appMenuItem.title = "Shortcut Launcher"
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: tr("Modifica"))
        for (title, action, key) in [
            (tr("Annulla (modifica)"), "undo:", "z"),
            (tr("Ripeti"), "redo:", "Z"),
            (tr("Taglia"), "cut:", "x"),
            (tr("Copia"), "copy:", "c"),
            (tr("Incolla"), "paste:", "v"),
            (tr("Seleziona tutto"), "selectAll:", "a")
        ] {
            editMenu.addItem(NSMenuItem(title: title, action: Selector(action), keyEquivalent: key))
        }
        editMenuItem.title = tr("Modifica")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenu = makeWindowMenu()
        let windowMenuItem = NSMenuItem()
        windowMenuItem.title = windowMenu.title
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApplication.shared.windowsMenu = windowMenu
        NSApplication.shared.mainMenu = mainMenu
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = ShortcutStatusBarIcon.makeTemplateImage()
        item.button?.imagePosition = .imageOnly
        item.button?.imageScaling = .scaleProportionallyDown
        item.button?.toolTip = "Shortcut Launcher"
        statusItem = item
        configureStatusMenu()
    }

    private func configureStatusMenu() {
        statusItem?.menu = makeBackgroundMenu(
            target: self,
            openMainAction: #selector(showMainWindow(_:)),
            settingsAction: #selector(showSettings(_:))
        )
        statusItem?.menu?.delegate = self
    }

    /// The windows drawn by SwiftUI update by themselves.
    private func updateLanguage() {
        configureMainMenu()
        configureStatusMenu()
        mainWindow?.window.title = tr("Le tue shortcut")
        settingsWindow?.title = tr("Impostazioni")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateBackgroundMenu(
            menu,
            shortcuts: model.shortcuts,
            searchHotKey: model.quickSearchIsActive ? model.quickSearchHotKey : nil,
            newVersion: model.updater.release?.version.description,
            timerCount: model.timers.timers.countdowns.count,
            target: self,
            searchAction: #selector(openQuickSearch(_:)),
            runAction: #selector(launchShortcut(_:)),
            updateAction: #selector(showUpdates(_:)),
            timersAction: #selector(openTimers(_:))
        )
    }

    /// The time left of the first timer to ring, beside the icon.
    private func showTimeLeft() {
        guard let button = statusItem?.button else { return }
        let next = model.timers.timers.countdowns.first
        statusItem?.length = next == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength
        button.imagePosition = next == nil ? .imageOnly : .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.title = next.map { TimerRequest.countdown($0.remaining(at: Date())) } ?? ""
        button.toolTip = next?.title ?? "Shortcut Launcher"
    }

    @objc private func openTimers(_ sender: Any?) {
        model.introduction?.skip()
        model.openSearch(text: "timer")
    }

    @objc private func openQuickSearch(_ sender: Any?) {
        model.introduction?.skip()
        model.openQuickSearch()
    }

    @objc private func launchShortcut(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.introduction?.skip()
        model.launch(id: id)
    }

    @objc private func showMainWindow(_ sender: Any?) {
        // It would be behind the introduction.
        model.introduction?.skip()
        mainWindow?.window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @objc private func showUpdates(_ sender: Any?) {
        model.settingsPage = .updates
        showSettings(sender)
    }

    @objc private func showSettings(_ sender: Any?) {
        model.introduction?.skip()
        if settingsWindow?.isVisible != true { model.transferSummary = nil }
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: ShortcutSettingsView.width, height: 360),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = tr("Impostazioni")
            window.isReleasedWhenClosed = false
            settingsWindow = window
            let hostingView = NSHostingView(rootView: ShortcutSettingsView(model: model) { [weak self] height in
                self?.fitSettings(to: height)
            })
            // The window follows the page by itself, keeping its title bar in place.
            hostingView.sizingOptions = []
            window.contentView = hostingView
            CapsuleStyle.apply(to: window)
            fitSettings(to: NSHostingView(
                rootView: ShortcutSettingsView(model: model).fixedSize(horizontal: false, vertical: true)
            ).fittingSize.height)
            window.center()
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// Shows the whole page when the screen allows it; on smaller screens, or with many keywords, it scrolls.
    private func fitSettings(to height: CGFloat) {
        guard let window = settingsWindow else { return }
        let area = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        // The content also extends below the transparent title bar.
        let titleBarHeight = window.frame.height - window.contentLayoutRect.height
        let fitting = min(height + titleBarHeight, area.height - 60)
        guard abs(fitting - window.frame.height) > 0.5 else { return }
        var frame = window.frame
        frame.origin.y = max(frame.maxY - fitting, area.minY)
        frame.size.height = fitting
        window.setFrame(
            frame,
            display: true,
            animate: window.isVisible && Motion.isOn
        )
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        guard !introduction.isOpen else {
            introduction.raise()
            return false
        }
        if !flag { showMainWindow(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // An open note would bring back the folder that has just been removed.
        if let reset = model.pendingReset { reset.removeSettings() } else { model.webSearch.saveNote() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

struct SettingsError {
    let title: String
    let message: String
}

@MainActor
final class ShortcutAppModel: ObservableObject {
    let store: ShortcutStore?
    let runner = ShortcutRunner(
        openURL: { NSWorkspace.shared.open($0) },
        openDefaultBrowser: { defaultBrowserURL().map { NSWorkspace.shared.open($0) } ?? false }
    )
    private let applicationToggle = ApplicationToggle()
    let hotKeys = GlobalHotKeyManager()
    let conversionOverlay = ConversionOverlayCoordinator()
    let terminalCapsule = TerminalCommandCapsuleCoordinator()
    let quickSearch = QuickSearchCoordinator()
    let applicationCatalog: ApplicationCatalog
    let webSearch: WebSearchCoordinator
    let timers: TimerCenter
    let timerAlert: TimerAlertCoordinator
    let notes: NoteBook
    let searchKeywords = SearchKeywordList()
    let quickSearchRecorder = HotKeyRecorder()
    let openFileRecorder = HotKeyRecorder()
    let updateNotifications: UpdateNotifications
    let updater: AppUpdater
    /// Errors appear in the main window, which may be closed when a shortcut starts from elsewhere.
    var onLaunchFailure: (() -> Void)?
    var onLanguageChange: (() -> Void)?
    var onLookChange: (() -> Void)?
    @Published private(set) var quickSearchHotKey = QuickSearchPreference.value(from: .standard)
    @Published private(set) var quickSearchIsActive = true
    @Published private(set) var openFileHotKey = OpenFileHotKey.value(from: .standard)
    @Published private(set) var shortcuts: [ShortcutDefinition]
    @Published var errorMessage: String?
    @Published var editor: ShortcutEditorModel?
    @Published var isEditorPresented = false
    @Published var searchText = ""
    @Published private(set) var shortcutListOrder: ShortcutListOrder = .current
    @Published var shortcutToDelete: ShortcutDefinition?
    /// Deleted a moment ago: the window offers to put it back.
    @Published private(set) var deletedShortcut: ShortcutDefinition?
    private var deletedPlace = 0
    private var hidingOffer: Task<Void, Never>?
    /// For ⌘Z in the main window: a deleted shortcut comes back, also later, and a moved one returns to its place.
    let undoManager = UndoManager()
    /// Told before a step of the list is added for ⌘Z.
    var onListStep: (() -> Void)?
    @Published private(set) var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var loginItemNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    /// The introduction on the screen: until it ends, the keys are its own.
    private(set) var introduction: Introduction?
    private var introductionUpdates: Set<AnyCancellable> = []
    /// Asked to show it, the first time or again.
    var onIntroduction: (() -> Void)?
    /// Whether the app was already on this Mac, also in a version without introduction.
    let hasBeenUsed: Bool
    /// What the app has saved is on its way out: it finishes when the app quits.
    private(set) var pendingReset: AppReset?
    private let support: URL
    @Published private(set) var fileAccessIsRefused = false
    private var isCheckingFileAccess = false
    @Published var settingsPage = SettingsPage.general
    @Published var settingsError: SettingsError?
    @Published var transferSummary: String?

    var filteredShortcuts: [ShortcutDefinition] {
        shortcutListOrder.applying(to: shortcuts, matching: searchText)
    }

    func cycleShortcutListOrder() {
        shortcutListOrder = shortcutListOrder.next
    }

    static let support = URL.applicationSupportDirectory.appendingPathComponent("ShortcutLauncherV2", isDirectory: true)

    init(support supportURL: URL = support) {
        support = supportURL
        let applicationCatalog = ApplicationCatalog()
        self.applicationCatalog = applicationCatalog
        let timers = TimerCenter()
        self.timers = timers
        let notes = NoteBook(support: supportURL)
        self.notes = notes
        webSearch = WebSearchCoordinator(timers: timers, notes: notes, catalog: applicationCatalog, history: LaunchHistory())
        let timerAlert = TimerAlertCoordinator(startAgain: timers.again)
        self.timerAlert = timerAlert
        timers.onRing = timerAlert.show
        let updateNotifications = UpdateNotifications()
        self.updateNotifications = updateNotifications
        updater = AppUpdater(notify: updateNotifications.announce)
        let file = supportURL.appendingPathComponent("shortcuts.json")
        hasBeenUsed = updater.lastCheck != nil || FileManager.default.fileExists(atPath: file.path)
        do {
            store = try ShortcutStore(fileURL: file)
            if let store { updateFixedNames(in: store) }
            shortcuts = store?.shortcuts ?? []
        } catch {
            store = nil
            shortcuts = []
            errorMessage = tr("Non riesco a leggere le shortcut salvate: \(error.localizedDescription)")
        }

        hotKeys.onTrigger = { [weak self] id in
            Task { @MainActor in self?.pressHotKey(of: id) }
        }
        applicationCatalog.refresh()
        hotKeys.onQuickSearch = { [weak self] in
            Task { @MainActor in
                // The introduction waits for its own combination in the place of this one.
                if let introduction = self?.introduction { introduction.combine() } else { self?.openQuickSearch() }
            }
        }
    }

    // MARK: Introduction

    func beginIntroduction(on size: CGSize) -> Introduction {
        applicationCatalog.refresh()
        let introduction = Introduction(
            layout: IntroductionLayout(size: size), shortcuts: shortcuts, applications: applicationCatalog.applications,
            options: SearchOptions.value(from: .standard), quickSearch: quickSearchHotKey, startsAtLogin: launchesAtLogin, isCalm: !Motion.isOn
        )
        self.introduction = introduction
        let music = NowPlayingCenter()
        introductionUpdates = [
            applicationCatalog.$applications.dropFirst().sink { [weak introduction] in introduction?.applications = $0 },
            // For who writes about it in the capsule of the introduction, as in the real one.
            music.$state.sink { [weak introduction] in
                introduction?.search.player = $0
                // Two songs at the same time are too many.
                if case .item(let item) = $0, item.isPlaying { introduction?.hasMusic = false }
            },
            introduction.search.$query.map(MusicRequest.isStarting).removeDuplicates().sink { [weak self] isAsked in
                if isAsked { music.start { self?.introduction != nil } } else { music.stop() }
            }
        ]
        // macOS tells this combination also to who does not have the keyboard, and to more than one app.
        hotKeys.register([])
        _ = hotKeys.registerQuickSearch(introduction.hotKey)
        introduction.onOpening = { [weak self] in self?.hotKeys.unregisterQuickSearch() }
        return introduction
    }

    func endIntroduction(_ end: Introduction.End) {
        introduction = nil
        introductionUpdates = []
        var problems: [String] = []
        for ready in end.shortcuts {
            do {
                try store?.create(name: ready.choice.title, action: ready.action, hotKey: ready.hotKey)
            } catch { problems.append(error.localizedDescription) }
        }
        shortcuts = store?.shortcuts ?? []
        refreshHotKeys()
        if !end.isSkipped, end.startsAtLogin != launchesAtLogin {
            setLaunchAtLogin(end.startsAtLogin)
            // The settings are closed: it is said in the main window.
            if let settingsError { problems.append(settingsError.message) }
            settingsError = nil
        }
        if let problem = problems.first { errorMessage = problem }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLoginItemStatus()
            settingsError = nil
        } catch {
            refreshLoginItemStatus()
            settingsError = SettingsError(
                title: tr("Impossibile aggiornare l’avvio al login"),
                message: error.localizedDescription
            )
        }
    }

    func setSearchFindsFiles(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: SearchOptions.filesKey)
        refreshFileAccess()
    }

    /// Asks macOS for the folders of the user the first time, then only reads the answer.
    func refreshFileAccess() {
        guard SearchOptions.value(from: .standard).findsFiles, !isCheckingFileAccess else { return }
        isCheckingFileAccess = true
        Task {
            let isAllowed = await Task.detached(priority: .userInitiated) { FileSearch.requestAccess() }.value
            fileAccessIsRefused = !isAllowed
            isCheckingFileAccess = false
        }
    }

    func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.message = tr("Scegli la cartella dove tenere gli appunti")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try notes.choose(url)
            settingsError = nil
        } catch {
            settingsError = SettingsError(title: tr("Impossibile usare questa cartella per gli appunti"), message: error.localizedDescription)
        }
    }

    func setUpdateFrequency(_ frequency: UpdateFrequency) {
        updater.setFrequency(frequency)
        if frequency != .never { updateNotifications.requestPermission() }
    }

    func setLook(_ look: AppLook) {
        UserDefaults.standard.set(look.rawValue, forKey: AppLook.key)
        onLookChange?()
    }

    func setLanguage(_ language: AppLanguage) {
        language.save(to: .standard)
        if let store {
            updateFixedNames(in: store)
            shortcuts = store.shortcuts
        }
        // Written in the previous language.
        transferSummary = nil
        onLanguageChange?()
    }

    func dismissSettingsError() {
        settingsError = nil
    }

    /// Takes away everything the app has saved, and quits: the next time it is as if it had just been installed.
    func reset() {
        webSearch.close()
        let reset = AppReset(support: support)
        do {
            try reset.removeFiles()
        } catch {
            settingsError = SettingsError(title: tr("Impossibile azzerare l’app"), message: error.localizedDescription)
            return
        }
        pendingReset = reset
        if SMAppService.mainApp.status != .notRegistered { try? SMAppService.mainApp.unregister() }
        updateNotifications.forget()
        NSApplication.shared.terminate(nil)
    }

    func refreshLoginItemStatus() {
        let status = SMAppService.mainApp.status
        launchesAtLogin = status == .enabled
        loginItemNeedsApproval = status == .requiresApproval
    }

    func save(
        name: String,
        action: ShortcutAction,
        hotKey: ShortcutHotKey
    ) throws {
        guard let store else { throw ShortcutError.shortcutNotFound }
        guard !quickSearchIsActive || hotKey != quickSearchHotKey else { throw ShortcutError.duplicateHotKey }
        if let existing = editor?.existing {
            try store.update(
                ShortcutDefinition(id: existing.id, name: name, action: action, hotKey: hotKey)
            )
        } else {
            try store.create(name: name, action: action, hotKey: hotKey)
        }
        shortcuts = store.shortcuts
        refreshHotKeys()
    }

    func beginEditing(_ shortcut: ShortcutDefinition? = nil) {
        let editor = ShortcutEditorModel(existing: shortcut)
        editor.onRecordingChange = { [weak self] in self?.pauseHotKeys($0) }
        self.editor = editor
        isEditorPresented = true
    }

    func requestDelete(_ shortcut: ShortcutDefinition) {
        shortcutToDelete = shortcut
    }

    func deletePendingShortcut() {
        guard let shortcutToDelete else { return }
        delete(shortcutToDelete)
        self.shortcutToDelete = nil
    }

    func delete(_ shortcut: ShortcutDefinition) {
        guard let store, let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        do {
            try store.delete(id: shortcut.id)
            shortcuts = store.shortcuts
            updateHotKeyError(hotKeys.unregister(shortcutID: shortcut.id))
            activateQuickSearch()
            onListStep?()
            undoManager.registerUndo(withTarget: self) { $0.restore(shortcut, at: index) }
            offerBack(shortcut, at: index)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Long enough to notice a mistake. After that there is still ⌘Z.
    private func offerBack(_ shortcut: ShortcutDefinition, at index: Int) {
        deletedShortcut = shortcut
        deletedPlace = index
        hidingOffer?.cancel()
        hidingOffer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.deletedShortcut = nil }
        }
    }

    /// The button that puts back the last deleted shortcut.
    func undoDelete() {
        if let deletedShortcut { restore(deletedShortcut, at: deletedPlace) }
    }

    private func restore(_ shortcut: ShortcutDefinition, at index: Int) {
        guard let store else { return }
        if deletedShortcut?.id == shortcut.id { deletedShortcut = nil }
        guard !shortcuts.contains(where: { $0.id == shortcut.id }) else {
            // The button has already put it back: ⌘Z goes on to the step before.
            if undoManager.isUndoing { Task { undoManager.undo() } }
            return
        }
        do {
            try store.restore(shortcut, at: index)
            shortcuts = store.shortcuts
            refreshHotKeys()
            if undoManager.isUndoing { undoManager.registerUndo(withTarget: self) { $0.delete(shortcut) } }
        } catch {
            let owner = shortcuts.first { $0.hotKey == shortcut.hotKey }
            errorMessage = owner.map {
                tr("Non posso rimettere «\(shortcut.name)»: \(shortcut.hotKey.displayText) ora avvia «\($0.name)». Cambia quella hotkey e riprova.")
            } ?? error.localizedDescription
            // Undo has used its step, but the user can free the keys and try again.
            Task { undoManager.registerUndo(withTarget: self) { $0.restore(shortcut, at: index) } }
        }
    }

    /// Not while the list shows only what was searched.
    var canReorder: Bool {
        shortcuts.count > 1 && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Puts a shortcut in another place of the list as it is on the screen, which becomes the order of the user.
    func move(_ id: UUID, to index: Int) {
        var ids = filteredShortcuts.map(\.id)
        guard canReorder, let old = ids.firstIndex(of: id), ids.indices.contains(index), index != old else { return }
        ids.insert(ids.remove(at: old), at: index)
        reorder(ids)
    }

    private func reorder(_ ids: [UUID]) {
        guard let store else { return }
        let before = shortcuts.map(\.id)
        do {
            try store.reorder(ids)
            shortcuts = store.shortcuts
            shortcutListOrder = .current
            onListStep?()
            undoManager.registerUndo(withTarget: self) { $0.reorder(before) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func finishEditing() {
        editor?.stopRecording()
        editor = nil
        isEditorPresented = false
    }

    func saveEditor() {
        guard let editor else { return }
        do {
            try save(
                name: editor.savedName,
                action: editor.action,
                hotKey: editor.hotKey
            )
            finishEditing()
        } catch {
            editor.errorMessage = error.localizedDescription
        }
    }

    func run(_ shortcut: ShortcutDefinition) throws {
        if case .convertFile = shortcut.action {
            conversionOverlay.chooseFileAndPresent()
            return
        }
        if case .searchWeb = shortcut.action {
            openSearch()
            return
        }
        if case .controlMusic = shortcut.action {
            openSearch(showing: .music)
            return
        }
        if case .runTerminalCommand(let command) = shortcut.action {
            terminalCapsule.prompt(initialCommand: command) { [weak self] request in
                Task { [weak self] in
                    do {
                        let result = try await Task.detached(priority: .userInitiated) {
                            try TerminalCommandRunner().run(
                                request.command,
                                in: request.workingDirectory,
                                interruption: request.interruption
                            )
                        }.value
                        self?.terminalCapsule.show(result)
                    } catch {
                        self?.terminalCapsule.showFailure(error.localizedDescription)
                    }
                }
            }
            return
        }
        try runner.run(shortcut.action)
    }

    func openSearch(text: String = "", showing start: WebSearchCoordinator.Start? = nil) {
        // Apps installed since the last search appear as soon as they are found.
        applicationCatalog.refresh()
        webSearch.toggle(
            text: text, showing: start, shortcuts: shortcuts, onRun: { [weak self] in self?.launch(id: $0) }
        ) { [weak self] url in
            guard !NSWorkspace.shared.open(url) else { return }
            self?.errorMessage = url.isFileURL
                ? tr("Non riesco ad aprire «\(url.deletingPathExtension().lastPathComponent)».")
                : tr("Non riesco ad aprire il browser per la ricerca.")
            self?.onLaunchFailure?()
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    /// For what was asked outside the main window, which may be closed.
    func showProblem(_ message: String) {
        errorMessage = message
        onLaunchFailure?()
    }

    func importShortcuts() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importShortcuts(from: url)
    }

    func importShortcuts(from url: URL) {
        guard let store else { return }
        transferSummary = nil
        do {
            let data = try Data(contentsOf: url)
            let file = ShortcutImport(try JSONDecoder().decode([ShortcutDefinition].self, from: data))
            guard file.accepted.isEmpty && file.refused.isEmpty || file.confirm() else { return }
            let imported = file.accepted
            try store.importShortcuts(imported)
            updateFixedNames(in: store)
            shortcuts = store.shortcuts
            transferSummary = imported.count == 1
                ? tr("1 shortcut importata.")
                : tr("\(imported.count) shortcut importate.")
            let failedNames = hotKeys.register(shortcuts)
            activateQuickSearch()
            if !failedNames.isEmpty {
                settingsError = SettingsError(
                    title: tr("Alcune hotkey non sono attive"),
                    message: hotKeyErrorMessage(failedNames)
                )
            }
        } catch {
            settingsError = SettingsError(
                title: tr("Importazione non riuscita"),
                message: error is DecodingError
                    ? tr("Il file non contiene shortcut valide.")
                    : error.localizedDescription
            )
        }
    }

    func exportShortcuts() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "shortcuts.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportShortcuts(to: url)
    }

    func exportShortcuts(to url: URL) {
        guard let store else { return }
        transferSummary = nil
        do {
            try store.exportData().write(to: url, options: .atomic)
            transferSummary = tr("Shortcut esportate in \(url.lastPathComponent).")
        } catch {
            settingsError = SettingsError(
                title: tr("Esportazione non riuscita"),
                message: error.localizedDescription
            )
        }
    }

    func refreshHotKeys() {
        guard let store else { return }
        updateHotKeyError(hotKeys.register(store.shortcuts))
        activateQuickSearch()
    }

    func openQuickSearch() {
        quickSearch.toggle(shortcuts: shortcuts) { [weak self] id in self?.launch(id: id) }
    }

    /// Runs a shortcut chosen in the menu bar or in the quick search.
    func launch(id: UUID) {
        errorMessage = nil
        run(id: id)
        if errorMessage != nil { onLaunchFailure?() }
    }

    func recordQuickSearchHotKey() {
        guard !quickSearchRecorder.isRecording else {
            quickSearchRecorder.cancel()
            return
        }
        quickSearchRecorder.start(onListening: { [weak self] in self?.pauseHotKeys($0) }) { [weak self] hotKey in
            if let hotKey { self?.setQuickSearchHotKey(hotKey) }
        }
    }

    /// Says which shortcut already has this hotkey.
    private func isTaken(_ hotKey: ShortcutHotKey) -> Bool {
        guard let owner = shortcuts.first(where: { $0.hotKey == hotKey }) else { return false }
        settingsError = SettingsError(
            title: tr("Hotkey già assegnata"),
            message: tr("\(hotKey.displayText) avvia già «\(owner.name)». Scegli un’altra combinazione.")
        )
        return true
    }

    func recordOpenFileHotKey() {
        guard !openFileRecorder.isRecording else {
            openFileRecorder.cancel()
            return
        }
        openFileRecorder.start(onListening: { [weak self] in self?.pauseHotKeys($0) }) { [weak self] hotKey in
            if let hotKey { self?.setOpenFileHotKey(hotKey) }
        }
    }

    private func setOpenFileHotKey(_ hotKey: ShortcutHotKey) {
        guard !isTaken(hotKey) else { return }
        guard OpenFileHotKey.isFree(hotKey), hotKey != quickSearchHotKey else {
            settingsError = SettingsError(
                title: tr("Hotkey già assegnata"),
                message: tr("\(hotKey.displayText) serve già alla capsula. Scegli un’altra combinazione.")
            )
            return
        }
        openFileHotKey = hotKey
        OpenFileHotKey.save(hotKey, to: .standard)
    }

    private func setQuickSearchHotKey(_ hotKey: ShortcutHotKey) {
        guard !isTaken(hotKey) else { return }
        quickSearchHotKey = hotKey
        QuickSearchPreference.save(hotKey, to: .standard)
    }

    /// While a hotkey is being chosen, the existing ones must reach the recorder instead of running.
    private func pauseHotKeys(_ paused: Bool) {
        hotKeys.register(paused ? [] : shortcuts)
        if !paused { activateQuickSearch() }
    }

    private func activateQuickSearch() {
        quickSearchIsActive = hotKeys.registerQuickSearch(quickSearchHotKey)
    }

    private func updateHotKeyError(_ failedNames: [String]) {
        errorMessage = failedNames.isEmpty ? nil : hotKeyErrorMessage(failedNames)
    }

    private func hotKeyErrorMessage(_ failedNames: [String]) -> String {
        tr("macOS non ha potuto registrare queste hotkey: \(failedNames.joined(separator: ", ")). Prova una combinazione diversa.")
    }

    /// Only the hotkey hides an app: who picks a shortcut from a list wants to see it.
    private func pressHotKey(of id: UUID) {
        if HotKeyHidePreference.value(from: .standard),
           let shortcut = shortcuts.first(where: { $0.id == id }),
           applicationToggle.hide(for: shortcut.action) { return }
        run(id: id)
    }

    private func run(id: UUID) {
        guard let shortcut = shortcuts.first(where: { $0.id == id }) else { return }
        do {
            try run(shortcut)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
