import AppKit
import Combine
import ServiceManagement
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
enum ShortcutMain {
    private static var appDelegate: ShortcutAppDelegate?

    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(
            DockIconPreference.activationPolicy(
                showInDock: DockIconPreference.value(from: .standard)
            )
        )
        let delegate = ShortcutAppDelegate()
        appDelegate = delegate
        application.delegate = delegate
        application.run()
    }
}

@MainActor
final class ShortcutAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = ShortcutAppModel()
    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var settingsShortcutMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMainMenu()
        configureStatusItem()
        model.onLanguageChange = { [weak self] in self?.updateLanguage() }
        model.onLookChange = { [weak self] in
            // What is inside the windows changes by itself.
            [self?.window, self?.settingsWindow].compactMap { $0 }.forEach(CapsuleStyle.apply)
        }
        model.onLaunchFailure = { [weak self] in self?.showMainWindow(nil) }
        model.updateNotifications.onOpen = { [weak self] in self?.showUpdates(nil) }
        model.updateNotifications.start()
        model.updater.start()
        model.webSearch.openSettings = { [weak self] in
            self?.model.settingsPage = .search
            self?.showSettings(nil)
        }
        model.timers.onTick = { [weak self] in self?.showTimeLeft() }
        showTimeLeft()
        settingsShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard settingsShortcutMatches(event) else { return event }
            self?.showSettings(nil)
            return nil
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = tr("Le tue shortcut")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: ShortcutHomeView(model: model) { [weak self] in self?.showSettings(nil) }
        )
        CapsuleStyle.apply(to: window)
        window.center()
        self.window = window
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
        window?.title = tr("Le tue shortcut")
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
        model.openSearch(text: "timer")
    }

    @objc private func openQuickSearch(_ sender: Any?) {
        model.openQuickSearch()
    }

    @objc private func launchShortcut(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.launch(id: id)
    }

    @objc private func showMainWindow(_ sender: Any?) {
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @objc private func showUpdates(_ sender: Any?) {
        model.settingsPage = .updates
        showSettings(sender)
    }

    @objc private func showSettings(_ sender: Any?) {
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
        if !flag { showMainWindow(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.webSearch.saveNote()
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
    @Published private(set) var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var loginItemNeedsApproval = SMAppService.mainApp.status == .requiresApproval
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

    init() {
        let applicationCatalog = ApplicationCatalog()
        self.applicationCatalog = applicationCatalog
        let timers = TimerCenter()
        self.timers = timers
        let supportURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ShortcutLauncherV2", isDirectory: true)
        let notes = NoteBook(support: supportURL)
        self.notes = notes
        webSearch = WebSearchCoordinator(timers: timers, notes: notes, catalog: applicationCatalog)
        let timerAlert = TimerAlertCoordinator(startAgain: timers.again)
        self.timerAlert = timerAlert
        timers.onRing = timerAlert.show
        let updateNotifications = UpdateNotifications()
        self.updateNotifications = updateNotifications
        updater = AppUpdater(notify: updateNotifications.announce)
        do {
            store = try ShortcutStore(fileURL: supportURL.appendingPathComponent("shortcuts.json"))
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
            Task { @MainActor in self?.openQuickSearch() }
        }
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
        guard let store else { return }
        do {
            try store.delete(id: shortcut.id)
            shortcuts = store.shortcuts
            updateHotKeyError(hotKeys.unregister(shortcutID: shortcut.id))
            activateQuickSearch()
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
