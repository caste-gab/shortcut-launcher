import AppKit
import Combine
import ShortcutCore
import SwiftUI
import UniformTypeIdentifiers

enum ShortcutActionChoice: String, CaseIterable, Identifiable {
    case application
    case website
    case fileOrFolder
    case together
    case browser
    case webSearch
    case convertFile
    case music
    case terminalCommand

    var id: String { rawValue }
    var title: String {
        switch self {
        case .application: tr("Apri un’app")
        case .website: tr("Apri un sito web")
        case .fileOrFolder: tr("Apri file/cartella")
        case .together: tr("Apri più cose")
        case .browser: tr("Apri browser")
        case .webSearch: tr("Ricerca magica")
        case .convertFile: tr("Converti file")
        case .music: tr("Musica")
        case .terminalCommand: tr("Comando Terminale")
        }
    }
    var systemImage: String {
        switch self {
        case .application: "macwindow"
        case .website: "link"
        case .fileOrFolder: "folder"
        case .together: "square.grid.2x2.fill"
        case .browser: "globe"
        case .webSearch: "magnifyingglass"
        case .convertFile: "arrow.triangle.2.circlepath"
        case .music: "music.note"
        case .terminalCommand: "terminal.fill"
        }
    }

    var color: CapsuleColor {
        switch self {
        case .application, .browser: .sky
        case .website, .music, .terminalCommand: .leaf
        case .fileOrFolder: .sun
        case .together, .webSearch: .pink
        case .convertFile: .coral
        }
    }

    /// Whether the user picks what to open. The other actions always do the same thing.
    var needsTarget: Bool {
        switch self {
        case .application, .website, .fileOrFolder, .together: true
        case .browser, .webSearch, .convertFile, .music, .terminalCommand: false
        }
    }

    /// The fixed names this action may have been saved with, in every language.
    var savedNames: Set<String> {
        switch self {
        case .application, .website, .fileOrFolder, .together: []
        case .browser: everyTranslation(of: "Apri browser")
        case .webSearch: everyTranslation(of: "Ricerca magica").union(Self.formerSearchNames)
        case .convertFile: everyTranslation(of: "Converti file")
        case .music: everyTranslation(of: "Musica")
        case .terminalCommand: everyTranslation(of: "Comando Terminale")
        }
    }

    /// How the search was called before it also calculated and found files.
    private static let formerSearchNames = ["Cerca online", "Cerca app e web", "Search apps and web", "Buscar apps y web"]

    init(_ action: ShortcutAction) {
        switch action {
        case .openApplication: self = .application
        case .openWebsite: self = .website
        case .openItem: self = .fileOrFolder
        case .openTogether: self = .together
        case .openDefaultBrowser: self = .browser
        case .searchWeb: self = .webSearch
        case .convertFile: self = .convertFile
        case .controlMusic: self = .music
        case .runTerminalCommand: self = .terminalCommand
        }
    }
}

/// Gives the actions with a fixed name the one of the current language. Names chosen by the user stay.
func updateFixedNames(in store: ShortcutStore) {
    for var shortcut in store.shortcuts {
        let choice = ShortcutActionChoice(shortcut.action)
        guard shortcut.name != choice.title, choice.savedNames.contains(shortcut.name) else { continue }
        shortcut.name = choice.title
        // The shortcut works with any name, so a failure here is not worth interrupting the user.
        try? store.update(shortcut)
    }
}

/// One of the things a shortcut opens together.
struct EditorItem: Identifiable, Equatable {
    let id = UUID()
    let choice: ShortcutActionChoice
    var target: String

    init(choice: ShortcutActionChoice, target: String = "") {
        self.choice = choice
        self.target = target
    }

    init(_ action: ShortcutAction) {
        choice = ShortcutActionChoice(action)
        target = switch action {
        case .openApplication(let target), .openWebsite(let target), .openItem(let target): target
        default: ""
        }
    }

    var action: ShortcutAction {
        switch choice {
        case .application: .openApplication(path: target)
        case .website: .openWebsite(url: target.trimmingCharacters(in: .whitespacesAndNewlines))
        default: .openItem(path: target)
        }
    }

    var title: String { action.targetName ?? target }
}

@MainActor
final class ShortcutEditorModel: ObservableObject {
    let existing: ShortcutDefinition?

    @Published var name: String
    @Published var actionChoice: ShortcutActionChoice
    @Published var target: String
    /// What the shortcut opens when it opens several things.
    @Published var items: [EditorItem] = []
    @Published var hotKey: ShortcutHotKey
    @Published var isRecording = false
    @Published var errorMessage: String?

    /// The existing hotkeys must pause while a new one is chosen, or they would run instead.
    var onRecordingChange: ((Bool) -> Void)?
    let recorder = HotKeyRecorder()

    var action: ShortcutAction {
        switch actionChoice {
        case .application:
            .openApplication(path: target.trimmingCharacters(in: .whitespacesAndNewlines))
        case .website:
            .openWebsite(url: target.trimmingCharacters(in: .whitespacesAndNewlines))
        case .fileOrFolder:
            .openItem(path: target)
        case .together:
            .openTogether(items.map(\.action))
        case .browser:
            .openDefaultBrowser
        case .webSearch:
            .searchWeb
        case .convertFile:
            .convertFile
        case .music:
            .controlMusic
        case .terminalCommand:
            .runTerminalCommand(command: target)
        }
    }

    var canSave: Bool {
        hasFixedName
            || !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && hasTarget
    }

    private var hasTarget: Bool {
        let targets = actionChoice == .together ? items.map(\.target) : [target]
        return !targets.isEmpty && targets.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// An action without anything to choose takes its own name, which the user cannot change.
    var hasFixedName: Bool { !actionChoice.needsTarget }

    /// `name` keeps what the user wrote, in case they go back to an action that needs it.
    var savedName: String { hasFixedName ? actionChoice.title : name }

    init(existing: ShortcutDefinition?) {
        self.existing = existing
        name = existing?.name ?? ""
        hotKey = existing?.hotKey ?? ShortcutHotKey(
            keyCode: 40,
            modifiers: .command,
            keyLabel: "K"
        )
        switch existing?.action {
        case .openApplication(let path):
            actionChoice = .application
            target = path
        case .openWebsite(let url):
            actionChoice = .website
            target = url
        case .openItem(let path):
            actionChoice = .fileOrFolder
            target = path
        case .openTogether(let actions):
            actionChoice = .together
            target = ""
            items = actions.map(EditorItem.init)
        case .openDefaultBrowser:
            actionChoice = .browser
            target = ""
        case .searchWeb:
            actionChoice = .webSearch
            target = ""
        case .convertFile:
            actionChoice = .convertFile
            target = ""
        case .controlMusic:
            actionChoice = .music
            target = ""
        case .runTerminalCommand(let command):
            actionChoice = .terminalCommand
            target = command
        case nil:
            actionChoice = .application
            target = ""
        }
        if hasFixedName { name = "" }
    }

    func chooseApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsOtherFileTypes = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                target = url.path
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    name = url.deletingPathExtension().lastPathComponent
                }
            }
        }
    }

    func chooseFileOrFolder() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.item]
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                target = url.path
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    name = url.lastPathComponent
                }
            }
        }
    }

    func chooseItems(_ choice: ShortcutActionChoice) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [choice == .application ? .applicationBundle : .item]
        panel.canChooseDirectories = choice != .application
        panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor [weak self] in self?.add(urls, as: choice) }
        }
    }

    func add(_ urls: [URL], as choice: ShortcutActionChoice) {
        for url in urls where !items.contains(where: { $0.choice == choice && $0.target == url.path }) {
            items.append(EditorItem(choice: choice, target: url.path))
        }
    }

    func addSite() {
        items.append(EditorItem(choice: .website))
    }

    func remove(_ item: EditorItem) {
        items.removeAll { $0.id == item.id }
    }

    /// Starts waiting for a new hotkey, or stops when it is already waiting.
    func startRecording(in window: NSWindow? = NSApplication.shared.keyWindow) {
        guard !isRecording else {
            stopRecording()
            return
        }
        isRecording = true
        recorder.start(in: window, onListening: { [weak self] in self?.onRecordingChange?($0) }) { [weak self] hotKey in
            if let hotKey { self?.hotKey = hotKey }
            self?.isRecording = false
        }
    }

    func stopRecording() {
        recorder.cancel()
    }

    func dismissError() {
        errorMessage = nil
    }
}

struct ShortcutEditorView: View {
    @ObservedObject var editor: ShortcutEditorModel
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            Text(editor.existing == nil ? tr("Nuova shortcut") : tr("Modifica shortcut"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WindowText())
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)

            if editor.hasFixedName {
                fixedName
            } else {
                CapsuleField(label: tr("Nome"), text: $editor.name)
            }

            actionChoices
                .padding(.vertical, 12)

            target

            HStack(spacing: CapsuleStyle.spacing) {
                Text(tr("Hotkey"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CapsuleStyle.secondaryText)
                Spacer()
                if editor.isRecording { HeldKeys(recorder: editor.recorder) }
                HotKeyButton(name: tr("Hotkey"), hotKey: editor.hotKey, recorder: editor.recorder) {
                    editor.startRecording()
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, CapsuleStyle.inset)
            .frame(height: CapsuleStyle.height)
            .modifier(CapsuleRowSurface(isFocused: editor.isRecording))

            hint(
                editor.isRecording
                    ? tr("Tieni premuti uno o più tra ⌘ ⌥ ⌃ ⇧ e premi un tasto. Esc per annullare.")
                    : tr("Le hotkey funzionano mentre l’app è aperta.")
            )

            HStack(spacing: CapsuleStyle.spacing) {
                Spacer()
                Button(tr("Annulla"), role: .cancel, action: onCancel)
                    .buttonStyle(CapsuleButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(editor.existing == nil ? tr("Crea") : tr("Salva"), action: onSave)
                    .buttonStyle(CapsuleButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!editor.canSave)
            }
            .padding(.top, 12)
        }
        .padding(20)
        .tint(.white)
        .alert(
            tr("Controlla i dati inseriti"),
            isPresented: Binding(
                get: { editor.errorMessage != nil },
                set: { if !$0 { editor.dismissError() } }
            )
        ) {
            Button("OK", role: .cancel, action: editor.dismissError)
        } message: {
            Text(editor.errorMessage ?? "")
        }
        .onDisappear(perform: editor.stopRecording)
    }

    /// Looks like the name field, without its border and fill: there is nothing to write.
    private var fixedName: some View {
        HStack(spacing: CapsuleStyle.spacing) {
            Text(tr("Nome"))
                .foregroundStyle(WindowText(kind: .secondary))
                .frame(width: 112, alignment: .leading)
            Text(editor.savedName)
                .foregroundStyle(WindowText())
            Spacer(minLength: 0)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 16)
        .frame(height: CapsuleStyle.height)
        .accessibilityElement(children: .combine)
        .help(tr("Questa azione ha un nome fisso"))
    }

    private var actionChoices: some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            Text(tr("Azione"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WindowText())
                .padding(.leading, 4)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: CapsuleStyle.spacing),
                    GridItem(.flexible(), spacing: CapsuleStyle.spacing)
                ],
                spacing: CapsuleStyle.spacing
            ) {
                ForEach(ShortcutActionChoice.allCases) { choice in
                    ActionChoiceButton(choice: choice, isSelected: editor.actionChoice == choice) {
                        editor.actionChoice = choice
                    }
                }
            }
        }
        .onChange(of: editor.actionChoice) { _, _ in editor.target = "" }
    }

    @ViewBuilder
    private var target: some View {
        switch editor.actionChoice {
        case .application:
            CapsuleField(label: tr("Applicazione"), text: $editor.target, choose: editor.chooseApplication)
        case .website:
            CapsuleField(label: tr("Indirizzo web"), text: $editor.target)
        case .fileOrFolder:
            CapsuleField(label: tr("File o cartella"), text: $editor.target, choose: editor.chooseFileOrFolder)
        case .together:
            EditorItemList(editor: editor)
        case .convertFile:
            actionHint(tr("Sceglierai il file da convertire quando attivi la shortcut."))
        case .music:
            actionHint(tr("Mostra cosa suona. Invio mette in pausa, ← e → cambiano brano."))
        case .terminalCommand:
            actionHint(tr("La capsula ti chiederà il comando quando attivi la shortcut."))
        case .webSearch:
            actionHint(tr("App, shortcut, siti, calcoli, timer, con ! i file e con \" gli appunti. Si regola nelle Impostazioni."))
        case .browser:
            EmptyView()
        }
    }

    /// Sits closer to the choices it explains than to the hotkey below.
    private func actionHint(_ text: String) -> some View {
        hint(text)
            .padding(.top, -10)
            .padding(.bottom, 12)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(WindowText(kind: .secondary))
            .padding(.horizontal, 16)
    }
}

/// The things a shortcut opens together, and the buttons that add more.
private struct EditorItemList: View {
    static let visibleRows = 3
    static let rowHeight: CGFloat = 36

    @ObservedObject var editor: ShortcutEditorModel

    private var listHeight: CGFloat {
        // Half a row more says that the list goes on.
        let rows = editor.items.count > Self.visibleRows ? CGFloat(Self.visibleRows) + 0.5 : CGFloat(editor.items.count)
        return rows * Self.rowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            if !editor.items.isEmpty {
                ScrollViewReader { list in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach($editor.items) { $item in
                                EditorItemRow(item: $item) { editor.remove(item) }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: listHeight)
                    .clipShape(RoundedRectangle(cornerRadius: CapsuleStyle.height / 2, style: .circular))
                    .modifier(CapsuleRowSurface())
                    .onChange(of: editor.items.count) { old, new in
                        if new > old, let id = editor.items.last?.id { list.scrollTo(id) }
                    }
                }
            }
            HStack(spacing: CapsuleStyle.spacing) {
                Text(editor.items.isEmpty ? tr("Aggiungi quello che vuoi aprire") : tr("Aggiungi"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CapsuleStyle.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(tr("App")) { editor.chooseItems(.application) }
                    .accessibilityLabel(tr("Aggiungi un’app"))
                Button(tr("Sito"), action: editor.addSite)
                    .accessibilityLabel(tr("Aggiungi un sito"))
                Button(tr("File")) { editor.chooseItems(.fileOrFolder) }
                    .accessibilityLabel(tr("Aggiungi un file o una cartella"))
            }
            .buttonStyle(CapsuleButtonStyle())
            .padding(.leading, 16)
            .padding(.trailing, CapsuleStyle.inset)
            .frame(height: CapsuleStyle.height)
            .modifier(CapsuleRowSurface())
        }
    }
}

private struct EditorItemRow: View {
    @Binding var item: EditorItem
    let remove: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            if item.choice == .website {
                CapsuleChip(systemImage: "link", color: .leaf)
                TextField(tr("Indirizzo web"), text: $item.target, prompt: Text(verbatim: "example.com"))
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onAppear { isFocused = item.target.isEmpty }
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.target))
                    .resizable()
                    .frame(width: CapsuleStyle.controlSize, height: CapsuleStyle.controlSize)
                    .accessibilityHidden(true)
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.target)
            }
            Spacer(minLength: 0)
            Button(action: remove) {
                Image(systemName: "xmark")
            }
            .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
            .help(tr("Togli"))
            .accessibilityLabel(tr("Togli \(item.title)"))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, CapsuleStyle.inset)
        .frame(height: EditorItemList.rowHeight)
    }
}

/// Shows a hotkey and, when clicked, waits for a new one.
struct HotKeyButton: View {
    let name: String
    let hotKey: ShortcutHotKey
    @ObservedObject var recorder: HotKeyRecorder
    let record: () -> Void

    var body: some View {
        Button(recorder.isRecording ? recorder.title : hotKey.displayText, action: record)
            .buttonStyle(CapsuleButtonStyle(kind: recorder.isRecording ? .primary : .secondary))
            .help(recorder.isRecording ? tr("Esc per annullare") : tr("Cambia la combinazione di tasti"))
            .accessibilityLabel(
                recorder.isRecording ? tr("Premi la combinazione") : "\(name) \(hotKey.displayText)"
            )
    }
}

/// The four keys a hotkey can start with. They go down while they are held.
private struct HeldKeys: View {
    @ObservedObject var recorder: HotKeyRecorder

    var body: some View {
        HStack(spacing: 4) {
            ForEach([ShortcutModifiers.command, .option, .control, .shift], id: \.rawValue) { key in
                let isDown = recorder.held.contains(key)
                Text(key.symbols.joined())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDown ? CapsuleStyle.onWhite : .white.opacity(0.9))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(isDown ? 1 : 0.14), in: Circle())
                    .scaleEffect(isDown ? 0.9 : 1)
                    .offset(y: isDown ? 2 : 0)
                    .animation(Motion.isOn ? .spring(response: 0.2, dampingFraction: 0.55) : nil, value: isDown)
            }
        }
        // The button beside them says the same in words.
        .accessibilityHidden(true)
    }
}

/// A labelled text field drawn as a capsule. Clicking anywhere on it starts typing.
struct CapsuleField: View {
    let label: String
    @Binding var text: String
    var choose: (() -> Void)?
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: CapsuleStyle.spacing) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(CapsuleStyle.secondaryText)
                .frame(width: 112, alignment: .leading)
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: Text(verbatim: ""))
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .focused($isFocused)
                .accessibilityLabel(label)
            if let choose {
                Button(tr("Scegli…"), action: choose)
                    .buttonStyle(CapsuleButtonStyle())
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, choose == nil ? 16 : CapsuleStyle.inset)
        .frame(height: CapsuleStyle.height)
        .modifier(CapsuleRowSurface(isFocused: isFocused))
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }
}

private struct ActionChoiceButton: View {
    let choice: ShortcutActionChoice
    let isSelected: Bool
    let action: () -> Void
    @StateObject private var hover = CapsuleHover()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                CapsuleChip(systemImage: choice.systemImage, color: choice.color, isSelected: isSelected)
                Text(choice.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, CapsuleStyle.inset)
            .frame(height: CapsuleStyle.height)
            .modifier(CapsuleRowSurface(isHovered: hover.isInside, isFocused: isSelected))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, Capsule())
        .onHover { hover.isInside = $0 }
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
