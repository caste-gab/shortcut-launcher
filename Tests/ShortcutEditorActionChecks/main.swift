import AppKit
import ShortcutConversion
import ShortcutCore
import SwiftUI

struct MenuFixtureProvider: ConversionProvider {
    let targetsBySource: [String: [ConversionTarget]]
    let failingSources: Set<String>
    let delayedSources: Set<String>

    init(
        targetsBySource: [String: [ConversionTarget]],
        failingSources: Set<String> = [],
        delayedSources: Set<String> = []
    ) {
        self.targetsBySource = targetsBySource
        self.failingSources = failingSources
        self.delayedSources = delayedSources
    }

    func destinations(for source: URL) async -> [ConversionTarget] {
        targetsBySource[source.lastPathComponent] ?? []
    }

    func convert(
        _ source: URL,
        to target: ConversionTarget,
        outputURL: URL,
        progress: @escaping @Sendable (ConversionProgress) -> Void
    ) async throws {
        progress(.fraction(0.5))
        if delayedSources.contains(source.lastPathComponent) {
            try await Task.sleep(for: .milliseconds(100))
        }
        if failingSources.contains(source.lastPathComponent) {
            throw FileConversionError.providerProducedNoOutput
        }
        try Data("converted-\(source.lastPathComponent)".utf8).write(to: outputURL)
        progress(.fraction(1))
    }
}

@MainActor
func waitFor(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1_000 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return condition()
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func approximatelyEqual(_ lhs: CGPoint, _ rhs: CGPoint, tolerance: CGFloat = 0.001) -> Bool {
    abs(lhs.x - rhs.x) <= tolerance && abs(lhs.y - rhs.y) <= tolerance
}

@main
@MainActor
enum ShortcutEditorActionChecks {
    /// Choosing a hotkey while the name is being edited.
    static func checkHotKeyRecording() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        application.finishLaunching()
        let editor = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Prova",
            action: .openWebsite(url: "https://example.com"),
            hotKey: ShortcutHotKey(keyCode: 0, modifiers: .command, keyLabel: "A")
        ))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 460, height: 560),
            styleMask: .titled, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ShortcutEditorView(editor: editor, onSave: {}, onCancel: {}))
        window.orderFrontRegardless()

        func settle(_ seconds: TimeInterval) {
            while let event = application.nextEvent(
                matching: .any, until: Date().addingTimeInterval(seconds), inMode: .default, dequeue: true
            ) { application.sendEvent(event) }
        }
        func type(_ keyCode: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) {
            application.postEvent(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            )!, atStart: false)
            // A marker behind the key tells when the key has been handled, however busy the Mac is.
            application.postEvent(NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, subtype: 0, data1: 0, data2: 0
            )!, atStart: false)
            while let event = application.nextEvent(
                matching: .any, until: Date().addingTimeInterval(5), inMode: .default, dequeue: true
            ), event.type != .applicationDefined { application.sendEvent(event) }
        }
        func nameField(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(nameField(in:)).first
        }
        func editName() {
            window.makeFirstResponder(nameField(in: window.contentView!))
            settle(0.1)
        }
        var pauses: [Bool] = []
        editor.onRecordingChange = { pauses.append($0) }

        settle(0.2)
        editName()
        check(window.firstResponder is NSTextView, "the name is being edited")
        editor.startRecording(in: window)
        settle(0.1)
        check(
            editor.isRecording && !(window.firstResponder is NSTextView),
            "choosing the hotkey takes the keyboard away from the name"
        )
        type(17, "t")
        check(editor.name == "Prova" && editor.isRecording, "a key without modifiers does not end up in the name")
        type(17, "t", [.control, .option])
        check(
            editor.hotKey.displayText == "⌥ ⌃ T" && !editor.isRecording && editor.name == "Prova",
            "the pressed combination becomes the hotkey"
        )
        check(!(window.firstResponder is NSTextView), "the name does not take the keyboard back")
        check(pauses == [true, false], "the other hotkeys pause only while choosing")

        editName()
        editor.startRecording(in: window)
        type(53, "\u{1b}")
        check(editor.hotKey.displayText == "⌥ ⌃ T" && !editor.isRecording, "Esc keeps the hotkey")
        editor.startRecording(in: window)
        editor.startRecording(in: window)
        check(!editor.isRecording && pauses.last == false, "clicking the hotkey again stops choosing")
        window.orderOut(nil)
    }

    /// Actions without an app, site, or file to choose are named by the app.
    static func checkFixedNames() {
        let hotKey = ShortcutHotKey(keyCode: 0, modifiers: .command, keyLabel: "A")
        let fixed: [ShortcutActionChoice: String] = [
            .browser: "Apri browser", .webSearch: "Ricerca magica",
            .convertFile: "Converti file", .music: "Musica", .terminalCommand: "Comando Terminale"
        ]
        for choice in ShortcutActionChoice.allCases {
            let editor = ShortcutEditorModel(existing: nil)
            editor.actionChoice = choice
            check(editor.hasFixedName == (fixed[choice] != nil), "\(choice.title): the name is fixed only without a choice")
            if let name = fixed[choice] {
                check(editor.canSave && editor.savedName == name, "\(choice.title): the app gives the name")
                editor.name = "Mio nome"
                check(editor.savedName == name, "\(choice.title): the name cannot be changed")
            } else {
                editor.target = "x"
                editor.items = [EditorItem(.openWebsite(url: "example.com"))]
                check(!editor.canSave, "\(choice.title): a name is still needed")
                editor.name = "Mio nome"
                check(editor.canSave && editor.savedName == "Mio nome", "\(choice.title): the name can be chosen")
            }
        }

        let switching = ShortcutEditorModel(existing: nil)
        switching.name = "Musica"
        switching.actionChoice = .convertFile
        switching.actionChoice = .application
        check(switching.savedName == "Musica", "trying another action does not lose the name already written")

        let old = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Terminale veloce", action: .runTerminalCommand(command: ""), hotKey: hotKey
        ))
        check(old.savedName == "Comando Terminale", "editing an older shortcut gives it the fixed name")
        old.actionChoice = .application
        check(old.name.isEmpty, "changing its action leaves the name to choose")

        func editableFields(_ choice: ShortcutActionChoice) -> Int {
            func count(_ view: NSView) -> Int {
                ((view as? NSTextField)?.isEditable == true ? 1 : 0) + view.subviews.map(count).reduce(0, +)
            }
            let editor = ShortcutEditorModel(existing: nil)
            editor.actionChoice = choice
            let view = NSHostingView(rootView: ShortcutEditorView(editor: editor, onSave: {}, onCancel: {}))
            view.frame = CGRect(x: 0, y: 0, width: 460, height: 560)
            view.layoutSubtreeIfNeeded()
            return count(view)
        }
        check(editableFields(.application) == 2, "an app shortcut has its name and app to fill in")
        check(fixed.keys.allSatisfy { editableFields($0) == 0 }, "a fixed name is shown but is not a text field")
    }

    /// One shortcut that opens apps, sites, and folders.
    static func checkSeveralThings() {
        let editor = ShortcutEditorModel(existing: nil)
        editor.actionChoice = .together
        editor.name = "Lavoro"
        check(!editor.canSave, "a group needs at least one thing")
        editor.add([URL(fileURLWithPath: "/System/Applications/Mail.app"), URL(fileURLWithPath: "/System/Applications/Notes.app")], as: .application)
        editor.add([URL(fileURLWithPath: "/tmp")], as: .fileOrFolder)
        editor.addSite()
        check(editor.items.count == 4 && !editor.canSave, "a site without an address is not finished")
        editor.items[3].target = " example.com "
        check(
            editor.canSave && editor.action == .openTogether([
                .openApplication(path: "/System/Applications/Mail.app"), .openApplication(path: "/System/Applications/Notes.app"),
                .openItem(path: "/tmp"), .openWebsite(url: "example.com")
            ]),
            "apps, folders, and sites are saved in the order they were added"
        )
        editor.add([URL(fileURLWithPath: "/tmp")], as: .fileOrFolder)
        check(editor.items.count == 4, "the same thing is not added twice")
        editor.remove(editor.items[0])
        check(editor.items.map(\.title) == ["Notes", "tmp", "example.com"], "a thing can be removed")

        let action = editor.action
        let saved = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Lavoro", action: action, hotKey: ShortcutHotKey(keyCode: 0, modifiers: .command, keyLabel: "A")
        ))
        check(
            saved.actionChoice == .together && saved.action == action && saved.canSave && ShortcutActionChoice(action) == .together,
            "a saved group opens again with all its things"
        )

        func height(_ count: Int) -> CGFloat {
            let editor = ShortcutEditorModel(existing: nil)
            editor.actionChoice = .together
            for number in 0..<count { editor.add([URL(fileURLWithPath: "/tmp/\(number)")], as: .fileOrFolder) }
            return NSHostingView(rootView: ShortcutEditorView(editor: editor, onSave: {}, onCancel: {}).frame(width: 460)).fittingSize.height
        }
        check(height(3) > height(1) && height(30) == height(20) && height(30) < 760, "a long group scrolls instead of leaving the screen")
    }

    /// The search action used to be called "Cerca online", then "Cerca app e web".
    static func checkFormerNames() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("FormerNameChecks-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("shortcuts.json")
        let store = try ShortcutStore(fileURL: file)
        func hotKey(_ code: UInt16) -> ShortcutHotKey { ShortcutHotKey(keyCode: code, modifiers: .command, keyLabel: "A") }
        try store.create(name: "Cerca online", action: .searchWeb, hotKey: hotKey(1))
        try store.create(name: "Il mio Google", action: .searchWeb, hotKey: hotKey(2))
        try store.create(name: "Cerca online", action: .openWebsite(url: "https://example.com"), hotKey: hotKey(3))
        for (offset, name) in ["Cerca app e web", "Search apps and web", "Buscar apps y web"].enumerated() {
            try store.create(name: name, action: .searchWeb, hotKey: hotKey(UInt16(4 + offset)))
        }
        let before = store.shortcuts
        updateFixedNames(in: store)
        check(
            store.shortcuts.map(\.name) == ["Ricerca magica", "Il mio Google", "Cerca online", "Ricerca magica", "Ricerca magica", "Ricerca magica"]
                && store.shortcuts.map(\.id) == before.map(\.id)
                && store.shortcuts.map(\.hotKey) == before.map(\.hotKey),
            "a saved search takes the new name, and names chosen by the user stay"
        )
        let reopened = try ShortcutStore(fileURL: file)
        check(reopened.shortcuts == store.shortcuts, "the new name is saved")
    }

    /// Images can also become smaller, or pages of one PDF.
    static func checkImageChoices(in directory: URL) async throws {
        func picture(_ name: String, _ width: Int, _ height: Int) throws -> URL {
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )!
            let url = directory.appendingPathComponent(name)
            try bitmap.representation(using: .png, properties: [:])!.write(to: url)
            return url
        }
        func loaded(_ urls: [URL]) async -> ConversionMenuModel {
            let menu = ConversionMenuModel(sourceURLs: urls)
            _ = await waitFor { !menu.isLoading }
            return menu
        }
        let large = try picture("Grande.png", 1500, 900)
        let small = try picture("Piccola.png", 300, 200)

        let menu = await loaded([large, small])
        check(menu.items.suffix(2) == [.sizes, .pdf] && menu.items.count == menu.destinations.count + 2, "images offer a smaller size and a PDF after the formats")
        let screenshot = await loaded([try picture("Schermata.png", 600, 454)])
        screenshot.choose(.sizes)
        check(screenshot.items == [.size(320), .size(160), .back], "a small screenshot can become smaller too")
        let icon = await loaded([try picture("Icona.png", 128, 128)])
        check(icon.items.last == .pdf && !icon.items.contains(.sizes), "only an image as small as an icon has no smaller size")

        menu.choose(.size(1280))
        check(!menu.isConverting, "a size cannot be chosen before opening the sizes")
        menu.choose(.sizes)
        check(menu.items == [.size(1280), .size(640), .size(320), .back] && !menu.isConverting, "the three largest sizes that make an image smaller are offered")
        menu.choose(.back)
        check(menu.items.first == .format(menu.destinations[0]), "going back shows the formats again")
        menu.choose(.sizes)
        menu.choose(.size(640))
        _ = await waitFor { !menu.isConverting }
        check(
            menu.resultURLs.map(\.lastPathComponent) == ["Grande-640px.png"] && menu.failureMessages.count == 1
                && menu.failureMessages[0].hasPrefix("Piccola.png: "),
            "the large image becomes smaller, and the small one says that it already is"
        )
        menu.choose(.back)
        check(menu.batchSummary == nil && menu.resultURLs.isEmpty, "a new choice starts without the old message")
        menu.choose(.pdf)
        _ = await waitFor { !menu.isConverting }
        check(
            menu.resultURLs.map(\.lastPathComponent) == ["Grande-converted.pdf"] && menu.batchSummary == nil && menu.errorMessage == nil,
            "several images become one PDF, and the menu says its name"
        )

        let text = directory.appendingPathComponent("Testo.txt")
        try Data("testo".utf8).write(to: text)
        let mixed = await loaded([large, text])
        check(mixed.items.isEmpty && mixed.errorMessage != nil, "with other files among them, images have no tools")
    }

    static func main() async throws {
        try checkFormerNames()
        checkFixedNames()
        checkSeveralThings()
        checkHotKeyRecording()
        check(
            ShortcutActionChoice.allCases.count == 9,
            "editor offers application, website, file, several things, browser, web search, conversion, music, and terminal actions"
        )

        let terminalChoice = ShortcutActionChoice.allCases.first {
            $0.title == "Comando Terminale"
        }
        check(terminalChoice != nil, "editor labels the new action Comando Terminale")
        if let terminalChoice {
            let terminalEditor = ShortcutEditorModel(existing: nil)
            terminalEditor.name = "Print greeting"
            terminalEditor.actionChoice = terminalChoice
            check(
                terminalEditor.action == .runTerminalCommand(command: "")
                    && terminalEditor.canSave,
                "terminal action saves without a configured command"
            )
            let legacyTerminal = ShortcutEditorModel(existing: ShortcutDefinition(
                name: "Legacy command",
                action: .runTerminalCommand(command: "printf 'Old V2'"),
                hotKey: ShortcutHotKey(keyCode: 24, modifiers: .command)
            ))
            check(
                legacyTerminal.actionChoice == .terminalCommand
                    && legacyTerminal.target == "printf 'Old V2'",
                "legacy terminal command remains available as an editable capsule draft"
            )
        }

        let browserChoice = ShortcutActionChoice.allCases.first { $0.title == "Apri browser" }
        check(browserChoice != nil, "editor labels the new action Apri browser")
        if let browserChoice {
            let browserEditor = ShortcutEditorModel(existing: nil)
            browserEditor.name = "Browser"
            browserEditor.actionChoice = browserChoice
            check(
                browserEditor.action == .openDefaultBrowser
                    && browserEditor.target.isEmpty
                    && browserEditor.canSave,
                "browser action saves without a target URL"
            )
        }

        let searchChoice = ShortcutActionChoice.allCases.first { $0.title == "Ricerca magica" }
        check(searchChoice != nil, "the editor offers the web search")
        if let searchChoice {
            let searchEditor = ShortcutEditorModel(existing: nil)
            searchEditor.actionChoice = searchChoice
            searchEditor.name = "Cerca"
            check(
                searchEditor.canSave && searchEditor.action == .searchWeb
                    && ShortcutActionChoice(.searchWeb) == searchChoice,
                "a web search needs only a name and a hotkey"
            )
        }
        let conversionChoice = ShortcutActionChoice.allCases.first { $0.title == "Converti file" }
        check(conversionChoice != nil, "editor labels the new action Converti file")
        if let conversionChoice {
            let conversionEditor = ShortcutEditorModel(existing: nil)
            conversionEditor.name = "Convert notes"
            conversionEditor.actionChoice = conversionChoice
            conversionEditor.target = ""
            check(
                conversionEditor.action == .convertFile
                    && conversionEditor.canSave,
                "conversion action saves without choosing a file at creation"
            )
            conversionEditor.target = "/tmp/should-not-be-saved.png"
            check(
                conversionEditor.action == .convertFile,
                "conversion action does not persist a file path"
            )
        }

        let pathWithTrailingSpace = "/tmp/Notes "
        let fileEditor = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Notes",
            action: .openItem(path: pathWithTrailingSpace),
            hotKey: ShortcutHotKey(keyCode: 31, modifiers: .command)
        ))
        check(
            fileEditor.action == .openItem(path: pathWithTrailingSpace),
            "editor preserves the exact selected file path"
        )

        let savedConversionEditor = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Convert notes",
            action: .convertFile,
            hotKey: ShortcutHotKey(keyCode: 32, modifiers: .command)
        ))
        check(
            savedConversionEditor.actionChoice.title == "Converti file"
                && savedConversionEditor.action == .convertFile
                && savedConversionEditor.target.isEmpty,
            "editor reopens a saved conversion action without a file path"
        )

        let savedTerminalEditor = ShortcutEditorModel(existing: ShortcutDefinition(
            name: "Print greeting",
            action: .runTerminalCommand(command: "printf 'Hello V2'"),
            hotKey: ShortcutHotKey(keyCode: 33, modifiers: .command)
        ))
        check(
            savedTerminalEditor.actionChoice.title == "Comando Terminale"
                && savedTerminalEditor.action == .runTerminalCommand(command: "printf 'Hello V2'"),
            "editor reopens a saved terminal command"
        )

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Notes.md")
        try Data("source".utf8).write(to: source)
        let target = ConversionTarget(fileExtension: "txt")
        let service = FileConversionService(providers: [
            MenuFixtureProvider(targetsBySource: ["Notes.md": [target]])
        ])
        let menu = ConversionMenuModel(sourceURLs: [source], service: service)
        var successCallbacks = 0
        menu.onConversionSucceeded = { successCallbacks += 1 }
        let menuLoaded = await waitFor { !menu.isLoading }
        check(menuLoaded && menu.destinations == [target], "conversion menu loads provider destinations")

        menu.choose(target)
        let menuFinished = await waitFor { !menu.isConverting }
        check(
            menuFinished
                && menu.resultURLs.last?.lastPathComponent == "Notes-converted.txt"
                && menu.progress == .fraction(1),
            "conversion menu reports the completed output and progress"
        )
        check(
            successCallbacks == 1,
            "successful conversion notifies completion once"
        )

        let cancelledMenu = ConversionMenuModel(sourceURLs: [source], service: service)
        var cancelledCallbacks = 0
        cancelledMenu.onConversionSucceeded = { cancelledCallbacks += 1 }
        let cancelledMenuLoaded = await waitFor { !cancelledMenu.isLoading }
        check(cancelledMenuLoaded, "conversion menu is ready before cancellation")
        cancelledMenu.choose(target)
        cancelledMenu.cancel()
        let cancellationFinished = await waitFor { !cancelledMenu.isConverting }
        check(
            cancellationFinished
                && cancelledMenu.progress == nil
                && cancelledMenu.activeItem == nil
                && cancelledCallbacks == 0,
            "cancelling the menu clears its active conversion state"
        )

        let unsupportedSource = directory.appendingPathComponent("Unknown.pdf")
        try Data("unsupported".utf8).write(to: unsupportedSource)
        let unsupportedMenu = ConversionMenuModel(sourceURLs: [unsupportedSource], service: service)
        let unsupportedMenuLoaded = await waitFor { !unsupportedMenu.isLoading }
        check(
            unsupportedMenuLoaded
                && unsupportedMenu.destinations.isEmpty
                && !unsupportedMenu.sourceUnavailable
                && unsupportedMenu.errorMessage != nil,
            "unsupported files stay in the empty menu state with an explanation"
        )

        let missingSource = directory.appendingPathComponent("Missing.md")
        let missingMenu = ConversionMenuModel(sourceURLs: [missingSource], service: service)
        let missingMenuLoaded = await waitFor { !missingMenu.isLoading }
        check(
            missingMenuLoaded
                && missingMenu.sourceUnavailable
                && missingMenu.errorMessage == FileConversionError.sourceUnavailable.localizedDescription,
            "a removed source is reported as unavailable instead of unsupported"
        )

        let failingService = FileConversionService(providers: [
            MenuFixtureProvider(
                targetsBySource: ["Notes.md": [target]],
                failingSources: ["Notes.md"]
            )
        ])
        let failingMenu = ConversionMenuModel(sourceURLs: [source], service: failingService)
        var failureCallbacks = 0
        failingMenu.onConversionSucceeded = { failureCallbacks += 1 }
        let failingMenuLoaded = await waitFor { !failingMenu.isLoading }
        failingMenu.choose(target)
        let failedConversionFinished = await waitFor { !failingMenu.isConverting }
        check(
            failingMenuLoaded
                && failedConversionFinished
                && failingMenu.errorMessage != nil
                && failingMenu.progress == nil
                && failureCallbacks == 0,
            "conversion failures remain visible and clear the active progress"
        )

        let pdf = ConversionTarget(fileExtension: "pdf")
        let rtf = ConversionTarget(fileExtension: "rtf")
        func makeSources(_ names: [String]) throws -> [URL] {
            try names.map { name in
                let url = directory.appendingPathComponent(name)
                try Data("source".utf8).write(to: url)
                return url
            }
        }

        let commonSources = try makeSources(["ComuneUno.md", "ComuneDue.md"])
        let commonService = FileConversionService(providers: [
            MenuFixtureProvider(
                targetsBySource: [
                    "ComuneUno.md": [pdf, rtf],
                    "ComuneDue.md": [pdf]
                ],
                delayedSources: ["ComuneUno.md", "ComuneDue.md"]
            )
        ])
        let commonMenu = ConversionMenuModel(sourceURLs: commonSources, service: commonService)
        let commonMenuLoaded = await waitFor { !commonMenu.isLoading }
        check(
            commonMenuLoaded && commonMenu.destinations == [pdf],
            "batch menu offers only formats supported by every file"
        )
        var observedAggregateProgress = false
        var batchCallbacks = 0
        var processedAtCallback = 0
        commonMenu.onConversionSucceeded = {
            batchCallbacks += 1
            processedAtCallback = commonMenu.processedCount
        }
        commonMenu.choose(pdf)
        observedAggregateProgress = await waitFor { commonMenu.progress == .fraction(0.25) }
        let commonMenuFinished = await waitFor { !commonMenu.isConverting }
        check(
            observedAggregateProgress
                && commonMenuFinished
                && commonMenu.resultURLs.map(\.lastPathComponent)
                    == ["ComuneUno-converted.pdf", "ComuneDue-converted.pdf"]
                && commonMenu.processedCount == 2
                && commonMenu.progress == .fraction(1),
            "batch converts all files sequentially and reports aggregate completion"
        )
        check(
            batchCallbacks == 1 && processedAtCallback == 2,
            "batch completion callback fires once after every file is processed"
        )

        let disjointSources = try makeSources(["SoloPDF.md", "SoloRTF.md"])
        let disjointService = FileConversionService(providers: [
            MenuFixtureProvider(targetsBySource: [
                "SoloPDF.md": [pdf],
                "SoloRTF.md": [rtf]
            ])
        ])
        let disjointMenu = ConversionMenuModel(sourceURLs: disjointSources, service: disjointService)
        let disjointMenuLoaded = await waitFor { !disjointMenu.isLoading }
        check(
            disjointMenuLoaded
                && disjointMenu.destinations.isEmpty
                && disjointMenu.errorMessage?.contains("comune") == true,
            "batch with no common format explains why conversion is unavailable"
        )

        let partialSources = try makeSources(["LottoUno.md", "LottoErrore.md", "LottoTre.md"])
        let partialService = FileConversionService(providers: [
            MenuFixtureProvider(
                targetsBySource: Dictionary(
                    uniqueKeysWithValues: partialSources.map { ($0.lastPathComponent, [pdf]) }
                ),
                failingSources: ["LottoErrore.md"]
            )
        ])
        let partialMenu = ConversionMenuModel(sourceURLs: partialSources, service: partialService)
        var partialCallbacks = 0
        partialMenu.onConversionSucceeded = { partialCallbacks += 1 }
        let partialMenuLoaded = await waitFor { !partialMenu.isLoading }
        partialMenu.choose(pdf)
        let partialMenuFinished = await waitFor { !partialMenu.isConverting }
        check(
            partialMenuLoaded
                && partialMenuFinished
                && partialMenu.resultURLs.map(\.lastPathComponent)
                    == ["LottoUno-converted.pdf", "LottoTre-converted.pdf"]
                && partialMenu.failureMessages.contains(where: { $0.contains("LottoErrore.md") })
                && partialMenu.batchSummary?.contains("2 di 3") == true
                && partialCallbacks == 1,
            "batch continues after a failed file and reports partial successes"
        )

        let allFailedSources = try makeSources(["ErroreUno.md", "ErroreDue.md"])
        let allFailedService = FileConversionService(providers: [
            MenuFixtureProvider(
                targetsBySource: Dictionary(
                    uniqueKeysWithValues: allFailedSources.map { ($0.lastPathComponent, [pdf]) }
                ),
                failingSources: Set(allFailedSources.map(\.lastPathComponent))
            )
        ])
        let allFailedMenu = ConversionMenuModel(sourceURLs: allFailedSources, service: allFailedService)
        var allFailedCallbacks = 0
        allFailedMenu.onConversionSucceeded = { allFailedCallbacks += 1 }
        let allFailedMenuLoaded = await waitFor { !allFailedMenu.isLoading }
        allFailedMenu.choose(pdf)
        let allFailedFinished = await waitFor { !allFailedMenu.isConverting }
        check(
            allFailedMenuLoaded
                && allFailedFinished
                && allFailedMenu.resultURLs.isEmpty
                && allFailedMenu.failureMessages.count == 2
                && allFailedMenu.batchSummary?.contains("0 di 2") == true
                && allFailedCallbacks == 0,
            "all-failed batch stays open without firing the success callback"
        )

        let cancellationSources = try makeSources(["AnnullaUno.md", "AnnullaDue.md", "AnnullaTre.md"])
        let cancellationService = FileConversionService(providers: [
            MenuFixtureProvider(
                targetsBySource: Dictionary(
                    uniqueKeysWithValues: cancellationSources.map { ($0.lastPathComponent, [pdf]) }
                ),
                delayedSources: ["AnnullaDue.md"]
            )
        ])
        let batchCancellation = ConversionMenuModel(
            sourceURLs: cancellationSources,
            service: cancellationService
        )
        var batchCancellationCallbacks = 0
        batchCancellation.onConversionSucceeded = { batchCancellationCallbacks += 1 }
        let batchCancellationLoaded = await waitFor { !batchCancellation.isLoading }
        batchCancellation.choose(pdf)
        let secondFileStarted = await waitFor { batchCancellation.currentFileIndex == 2 }
        batchCancellation.cancel()
        let batchCancellationFinished = await waitFor { !batchCancellation.isConverting }
        check(
            batchCancellationLoaded
                && secondFileStarted
                && batchCancellationFinished
                && batchCancellation.resultURLs.map(\.lastPathComponent)
                    == ["AnnullaUno-converted.pdf"]
                && batchCancellation.batchSummary?.localizedCaseInsensitiveContains("annull") == true
                && batchCancellationCallbacks == 0,
            "batch cancellation preserves earlier output and skips remaining files"
        )

        try await checkImageChoices(in: directory)

        let top = CircleMenuLayout.itemCenter(index: 0, count: 5)
        check(
            approximatelyEqual(top, CGPoint(x: 230, y: 90)),
            "circle menu starts at the top of the ring"
        )
        let positions = (0..<12).map { CircleMenuLayout.itemCenter(index: $0, count: 12) }
        let allInsideWindow = positions.allSatisfy { point in
            point.x - CircleMenuLayout.itemSize.width / 2 >= 0
                && point.x + CircleMenuLayout.itemSize.width / 2 <= CircleMenuLayout.windowSize.width
                && point.y - CircleMenuLayout.itemSize.height / 2 >= 0
                && point.y + CircleMenuLayout.itemSize.height / 2 <= CircleMenuLayout.windowSize.height
        }
        check(allInsideWindow, "circle menu format icons stay inside the overlay window")
        check(
            CircleMenuLayout.backdropDiameter / 2 + 22
                <= min(
                    CircleMenuLayout.center.x,
                    CircleMenuLayout.center.y,
                    CircleMenuLayout.windowSize.height - CircleMenuLayout.center.y
                ),
            "circle menu backdrop shadow fits without clipping"
        )

        let hoverCount = 5
        let hoverCentersMatch = (0..<hoverCount).allSatisfy { index in
            CircleMenuLayout.itemIndex(
                at: CircleMenuLayout.itemCenter(index: index, count: hoverCount),
                count: hoverCount
            ) == index
        }
        check(hoverCentersMatch, "circle menu hover maps each item center to its destination")
        check(
            CircleMenuLayout.itemIndex(at: CircleMenuLayout.center, count: hoverCount) == nil
                && CircleMenuLayout.itemIndex(at: .zero, count: 0) == nil,
            "circle menu hover ignores the center and an empty ring"
        )
        let movIcon = CircleMenuIcons.cgImage(for: "mov")
        let movIconAgain = CircleMenuIcons.cgImage(for: "MOV")
        check(
            movIcon != nil
                && movIcon === movIconAgain
                && (movIcon?.width ?? 0) >= 128
                && (movIcon?.height ?? 0) >= 128,
            "circle menu caches one high-resolution CGImage per format"
        )

        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        check(
            CircleMenuLayout.windowOrigin(
                cursor: CGPoint(x: 10, y: 10),
                visibleFrame: visibleFrame
            ) == CGPoint(x: 0, y: 0),
            "circle menu clamps to the bottom-left screen edge"
        )
        check(
            CircleMenuLayout.windowOrigin(
                cursor: CGPoint(x: 1430, y: 890),
                visibleFrame: visibleFrame
            ) == CGPoint(x: 980, y: 400),
            "circle menu clamps to the top-right screen edge"
        )
        check(
            CircleMenuLayout.windowOrigin(
                cursor: CGPoint(x: 720, y: 450),
                visibleFrame: visibleFrame
            ) == CGPoint(x: 490, y: 200),
            "circle menu centers on the cursor when it fits"
        )

        check(
            CircleMenuLayout.windowOrigin(cursor: CGPoint(x: 720.85, y: 450.3), visibleFrame: visibleFrame) == CGPoint(x: 491, y: 200),
            "circle menu starts on a whole point, or macOS would make its window larger"
        )

        let smallVisibleFrame = CGRect(x: 17, y: 31, width: 360, height: 320)
        let smallFrameScale = CircleMenuLayout.scale(fitting: smallVisibleFrame)
        let fittedSize = CGSize(
            width: CircleMenuLayout.windowSize.width * smallFrameScale,
            height: CircleMenuLayout.windowSize.height * smallFrameScale
        )
        let fittedOrigin = CircleMenuLayout.windowOrigin(
            cursor: CGPoint(x: 197, y: 191),
            visibleFrame: smallVisibleFrame,
            size: fittedSize
        )
        check(
            CircleMenuLayout.scale(fitting: visibleFrame) == 1
                && abs(smallFrameScale - 0.64) < 0.001,
            "circle menu stays full size on normal screens and scales down on small screens"
        )
        check(
            CircleMenuLayout.scale(fitting: visibleFrame, chosen: 1.5) == 1.5
                && CircleMenuLayout.scale(fitting: visibleFrame, chosen: 0.8) == 0.8
                && CircleMenuLayout.scale(fitting: smallVisibleFrame, chosen: 2) == smallFrameScale,
            "circle menu follows the chosen size as far as the screen allows"
        )
        check(
            fittedOrigin.x >= smallVisibleFrame.minX
                && fittedOrigin.y >= smallVisibleFrame.minY
                && fittedOrigin.x + fittedSize.width <= smallVisibleFrame.maxX
                && fittedOrigin.y + fittedSize.height <= smallVisibleFrame.maxY,
            "scaled circle menu remains inside a small visible frame"
        )
    }
}
