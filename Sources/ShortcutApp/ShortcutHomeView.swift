import ShortcutCore
import SwiftUI

struct ShortcutHomeView: View {
    @ObservedObject var model: ShortcutAppModel
    @StateObject private var dragState = ShortcutDragState()
    let openSettings: () -> Void
    @AppStorage(AppLanguage.key) private var language = AppLanguage.automatic

    var body: some View {
        VStack(spacing: 0) {
            if model.store == nil {
                CapsuleMessage(
                    systemImage: "exclamationmark.triangle.fill",
                    title: tr("Impossibile caricare le shortcut"),
                    detail: model.errorMessage ?? tr("Riavvia l’app dopo aver verificato i dati salvati.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { settingsButton.padding(.horizontal, CapsuleStyle.windowMargin) }
            } else if model.shortcuts.isEmpty {
                emptyState
                    .overlay(alignment: .topTrailing) { settingsButton.padding(.horizontal, CapsuleStyle.windowMargin) }
            } else {
                VStack(spacing: 12) {
                    commandBar
                    shortcutList
                }
            }
            if let deleted = model.deletedShortcut {
                DeletedShortcutBar(name: deleted.name, undo: model.undoDelete)
                    .padding(.top, CapsuleStyle.spacing)
                    .padding([.horizontal, .bottom], CapsuleStyle.windowMargin)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.isOn ? .easeOut(duration: 0.2) : nil, value: model.deletedShortcut)
        // Draws every text again in the new language.
        .id(language)
        .padding(.top, 4)
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 340, maxHeight: .infinity)
        .capsuleWindow(.sky)
        .tint(.white)
        .sheet(isPresented: $model.isEditorPresented, onDismiss: model.finishEditing) {
            if let editor = model.editor {
                ShortcutEditorView(
                    editor: editor,
                    onSave: model.saveEditor,
                    onCancel: model.finishEditing
                )
                .frame(width: 460)
                .capsuleWindow(.sun)
                .presentationBackground { CapsuleWindowBackground(color: .sun) }
            }
        }
        .alert(
            tr("Operazione non riuscita"),
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.dismissError() } }
            )
        ) {
            Button("OK", role: .cancel, action: model.dismissError)
        } message: {
            Text(model.errorMessage ?? "")
        }
        .confirmationDialog(
            tr("Eliminare “\(model.shortcutToDelete?.name ?? "")”?"),
            isPresented: Binding(
                get: { model.shortcutToDelete != nil },
                set: { if !$0 { model.shortcutToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(tr("Elimina"), role: .destructive, action: model.deletePendingShortcut)
            Button(tr("Annulla"), role: .cancel) { model.shortcutToDelete = nil }
        }
        .onAppear(perform: model.refreshHotKeys)
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            CapsuleMessage(
                systemImage: "keyboard",
                title: tr("Crea la tua prima shortcut"),
                detail: tr("Apri app, siti e file con un clic o una combinazione di tasti.")
            )
            HStack(spacing: CapsuleStyle.spacing) {
                Button(tr("Rivedi l’introduzione")) { model.onIntroduction?() }
                    .buttonStyle(CapsuleButtonStyle())
                Button(tr("Crea shortcut")) {
                    model.beginEditing()
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    /// Search, order, settings, and the main action, laid out like the Terminal capsule.
    private var commandBar: some View {
        SearchCapsule(text: $model.searchText) {
            Button {
                model.cycleShortcutListOrder()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
            .help(tr("Ordine: \(model.shortcutListOrder.title)"))
            .accessibilityLabel(tr("Ordine: \(model.shortcutListOrder.title)"))

            settingsButton

            Button {
                model.beginEditing()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(CapsuleButtonStyle(kind: .primary, isRound: true))
            .help(tr("Crea una shortcut"))
            .accessibilityLabel(tr("Nuova shortcut"))
        }
        .padding(.horizontal, CapsuleStyle.windowMargin)
    }

    private var settingsButton: some View {
        Button(action: openSettings) {
            Image(systemName: "gearshape.fill")
        }
        .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
        .help(tr("Impostazioni ⌘,"))
        .accessibilityLabel(tr("Impostazioni"))
    }

    @ViewBuilder
    private var shortcutList: some View {
        if model.filteredShortcuts.isEmpty {
            CapsuleMessage(
                systemImage: "magnifyingglass",
                title: tr("Nessuna shortcut trovata"),
                detail: tr("Prova un altro nome o indirizzo.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 32)
        } else {
            let shortcuts = model.filteredShortcuts
            ScrollViewReader { scroll in
                ScrollView {
                    // Not a lazy one: it would drop the row that is dragged once its first place is out of sight.
                    VStack(spacing: CapsuleStyle.spacing) {
                        ForEach(Array(shortcuts.enumerated()), id: \.element.id) { index, shortcut in
                            ShortcutCapsule(
                                shortcut: shortcut,
                                summary: actionSummary(shortcut.action),
                                run: { run(shortcut) },
                                move: model.canReorder ? { model.move(shortcut.id, to: index + $0) } : nil,
                                edit: { model.beginEditing(shortcut) },
                                delete: { model.requestDelete(shortcut) }
                            )
                            .modifier(DraggableRow(
                                state: dragState, ids: shortcuts.map(\.id), index: index, isEnabled: model.canReorder,
                                scrollTo: { id in withAnimation(Motion.isOn ? .easeOut(duration: 0.16) : nil) { scroll.scrollTo(id) } },
                                move: model.move
                            ))
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(ShortcutDragState.space)).minY } action: { dragState.top = $0 }
                    .padding(.horizontal, CapsuleStyle.windowMargin)
                    .padding(.bottom, CapsuleStyle.windowMargin)
                }
                // A scroll bar would make the capsules narrower than the one above them.
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dragState.height = $0 }
                .coordinateSpace(.named(ShortcutDragState.space))
            }
        }
    }

    private func run(_ shortcut: ShortcutDefinition) {
        do {
            try model.run(shortcut)
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func actionSummary(_ action: ShortcutAction) -> String {
        switch action {
        case .openApplication(let path):
            return tr("Apri app · \(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)")
        case .openWebsite(let url):
            return tr("Apri sito · \(url)")
        case .openItem(let path):
            return tr("Apri file/cartella · \(URL(fileURLWithPath: path).lastPathComponent)")
        case .openTogether(let actions):
            return tr("Apri insieme · \(actions.compactMap(\.targetName).joined(separator: ", "))")
        case .openDefaultBrowser:
            return tr("Apri browser")
        case .searchWeb:
            return ShortcutActionChoice.webSearch.title
        case .convertFile:
            return tr("Converti file")
        case .controlMusic:
            return tr("Musica")
        case .runTerminalCommand:
            return tr("Comando Terminale")
        }
    }
}

private struct SearchCapsule<Actions: View>: View {
    @Binding var text: String
    @ViewBuilder let actions: Actions
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: CapsuleStyle.spacing) {
            CapsuleChip(systemImage: "magnifyingglass", color: .pink)
            TextField(tr("Cerca shortcut"), text: $text, prompt: Text(verbatim: ""))
            .textFieldStyle(.plain)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .focused($isFocused)
            .onExitCommand { text = "" }
            .accessibilityLabel(tr("Cerca shortcut"))
            .background(alignment: .leading) {
                // The system prompt ignores its color while the field does not have the keyboard.
                if text.isEmpty {
                    Text(tr("Cerca shortcut"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(CapsuleStyle.secondaryText)
                        .accessibilityHidden(true)
                }
            }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
                .help(tr("Cancella la ricerca (Esc)"))
                .accessibilityLabel(tr("Cancella la ricerca"))
            }
            actions
        }
        .padding(.horizontal, CapsuleStyle.inset)
        .frame(height: CapsuleStyle.height)
        .modifier(CapsuleRowSurface(isFocused: isFocused))
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }
}

/// Says what was deleted, with the way to have it back.
private struct DeletedShortcutBar: View {
    let name: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            CapsuleChip(systemImage: "trash.fill", color: .coral)
            CapsuleLabel(title: tr("«\(name)» eliminata"))
            Button(tr("Annulla (modifica)"), action: undo)
                .buttonStyle(CapsuleButtonStyle())
                .help("⌘Z")
        }
        .padding(.horizontal, CapsuleStyle.inset)
        .frame(height: CapsuleStyle.height)
        .modifier(CapsuleRowSurface())
        .onAppear { AccessibilityNotification.Announcement(tr("«\(name)» eliminata")).post() }
    }
}

private struct ShortcutCapsule: View {
    let shortcut: ShortcutDefinition
    let summary: String
    let run: () -> Void
    /// Up (-1) or down (1) in the list. Nil while the order cannot change.
    let move: ((Int) -> Void)?
    let edit: () -> Void
    let delete: () -> Void
    @StateObject private var hover = CapsuleHover()

    var body: some View {
        HStack(spacing: 2) {
            Button(action: run) {
                HStack(spacing: 10) {
                    CapsuleChip(
                        systemImage: ShortcutActionChoice(shortcut.action).systemImage,
                        color: ShortcutActionChoice(shortcut.action).color
                    )
                    // An action with a fixed name already says what it does.
                    CapsuleLabel(title: shortcut.name, detail: summary == shortcut.name ? nil : summary)
                    CapsuleKeys(text: shortcut.hotKey.displayText)
                        .accessibilityLabel(tr("Hotkey \(shortcut.hotKey.displayText)"))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .contentShape(.focusEffect, Capsule())
            .accessibilityHint(tr("Esegue questa shortcut"))
            .accessibilityActions {
                // For who cannot drag.
                if let move {
                    Button(tr("Sposta su")) { move(-1) }
                    Button(tr("Sposta giù")) { move(1) }
                }
            }
            .help(move == nil ? "" : tr("Trascina per cambiare l’ordine"))
            .padding(.trailing, 6)

            Button(action: edit) {
                Image(systemName: "pencil")
            }
            .help(tr("Modifica \(shortcut.name)"))
            .accessibilityLabel(tr("Modifica \(shortcut.name)"))

            Button(action: delete) {
                Image(systemName: "trash")
            }
            .help(tr("Elimina \(shortcut.name)"))
            .accessibilityLabel(tr("Elimina \(shortcut.name)"))
        }
        .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
        .padding(.horizontal, 10)
        .frame(height: CapsuleStyle.rowHeight)
        .modifier(CapsuleRowSurface(isHovered: hover.isInside))
        .onHover { hover.isInside = $0 }
    }
}
