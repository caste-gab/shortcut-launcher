import AppKit
import ShortcutCore
import SwiftUI

/// The pages of the settings.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case appearance
    case search
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: tr("Generali")
        case .appearance: tr("Aspetto")
        case .search: tr("Ricerca")
        case .updates: tr("Aggiornamenti")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintpalette.fill"
        case .search: "magnifyingglass"
        case .updates: "arrow.down.circle.fill"
        }
    }

    var color: CapsuleColor {
        switch self {
        case .general: .sun
        case .appearance: .leaf
        case .search: .pink
        case .updates: .coral
        }
    }
}

struct ShortcutSettingsView: View {
    static let width: CGFloat = 480
    private static let pageBarHeight: CGFloat = 84

    @ObservedObject private var model: ShortcutAppModel
    @ObservedObject private var updater: AppUpdater
    @ObservedObject private var updateNotifications: UpdateNotifications
    @ObservedObject private var searchKeywords: SearchKeywordList
    @ObservedObject private var notes: NoteBook
    @AppStorage(DockIconPreference.key) private var showAppInDock = true
    @AppStorage(HotKeyHidePreference.key) private var hotKeyHidesApp = true
    @AppStorage(ConversionMenuPreference.key) private var keepConversionMenuOpen = true
    @AppStorage(AppLanguage.key) private var language = AppLanguage.automatic
    @AppStorage(SearchEngine.key) private var searchEngine = SearchEngine.google
    @AppStorage(SearchOptions.calculationsKey) private var searchCalculates = true
    @AppStorage(SearchOptions.timersKey) private var searchStartsTimers = true
    @AppStorage(SearchOptions.notesKey) private var searchTakesNotes = true
    @AppStorage(SearchOptions.musicKey) private var searchControlsMusic = true
    @AppStorage(SearchOptions.macKey) private var searchControlsMac = true
    @AppStorage(TimerSound.key) private var timerSound = TimerSound.value(from: .standard)
    @AppStorage(SearchOptions.filesKey) private var searchFindsFiles = false
    @AppStorage(AppLook.key) private var look = AppLook.initial
    @AppStorage(Motion.key) private var isAnimated = true
    @AppStorage(CapsuleSizePreference.key) private var capsuleSize = 1.0
    @StateObject private var confirmation = ResetConfirmation()
    /// Told the height that shows the whole page, every time it changes.
    private let onHeightChange: (CGFloat) -> Void

    init(model: ShortcutAppModel, onHeightChange: @escaping (CGFloat) -> Void = { _ in }) {
        self.model = model
        updater = model.updater
        updateNotifications = model.updateNotifications
        searchKeywords = model.searchKeywords
        notes = model.notes
        self.onHeightChange = onHeightChange
    }

    var body: some View {
        VStack(spacing: 0) {
            pageBar
            ScrollView {
                page
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        onHeightChange(height + Self.pageBarHeight)
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            // Every page starts from its top.
            .id(model.settingsPage)
        }
        .toggleStyle(.switch)
        .tint(.green)
        .frame(width: Self.width)
        .capsuleWindow(model.settingsPage.color)
        .sheet(item: $searchKeywords.editor) { editor in
            SearchKeywordEditorView(
                editor: editor,
                onSave: searchKeywords.saveEditor,
                onCancel: { searchKeywords.editor = nil }
            )
            .capsuleWindow(.sky)
            .presentationBackground { CapsuleWindowBackground(color: .sky) }
        }
        .alert(
            model.settingsError?.title ?? "",
            isPresented: Binding(
                get: { model.settingsError != nil },
                set: { if !$0 { model.dismissSettingsError() } }
            )
        ) {
            Button("OK", role: .cancel, action: model.dismissSettingsError)
        } message: {
            Text(model.settingsError?.message ?? "")
        }
    }

    private var pageBar: some View {
        HStack(spacing: CapsuleStyle.spacing) {
            ForEach(SettingsPage.allCases) { page in
                PageButton(
                    page: page,
                    isSelected: page == model.settingsPage,
                    hasNews: page == .updates && updater.release != nil
                ) {
                    model.settingsPage = page
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(height: Self.pageBarHeight, alignment: .top)
    }

    @ViewBuilder
    private var page: some View {
        switch model.settingsPage {
        case .general: rows { general }
        case .appearance: rows { appearance }
        case .search: search
        case .updates: rows { updates }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var general: some View {
        Toggle(isOn: $showAppInDock) {
            CapsuleLabel(title: tr("Mostra nel Dock"))
        }
        .onChange(of: showAppInDock) { _, showInDock in
            NSApplication.shared.setActivationPolicy(
                DockIconPreference.activationPolicy(showInDock: showInDock)
            )
        }
        .modifier(SettingCapsule(systemImage: "dock.rectangle", color: .sky))

        Toggle(isOn: Binding(get: { model.launchesAtLogin }, set: model.setLaunchAtLogin)) {
            CapsuleLabel(title: tr("Avvia al login"), detail: loginDetail, detailLines: nil)
        }
        .modifier(SettingCapsule(systemImage: "power", color: .sun))

        Toggle(isOn: $hotKeyHidesApp) {
            CapsuleLabel(
                title: tr("Stesso tasto per nascondere"),
                detail: tr("Se l’app è già davanti, la sua hotkey la nasconde."),
                detailLines: nil
            )
        }
        .modifier(SettingCapsule(systemImage: "eye.slash.fill", color: .pink))

        HStack(spacing: 10) {
            CapsuleLabel(
                title: tr("Lingua dell’app"),
                detail: tr("I pannelli di macOS la seguono dal prossimo avvio."),
                detailLines: nil
            )
            ChoiceMenu(
                label: tr("Lingua dell’app"),
                selection: Binding(get: { language }, set: model.setLanguage),
                choices: AppLanguage.allCases,
                title: \.title
            )
        }
        .modifier(SettingCapsule(systemImage: "character.bubble.fill", color: .leaf))

        HStack(spacing: CapsuleStyle.spacing) {
            CapsuleLabel(
                title: tr("Le tue shortcut"),
                detail: model.transferSummary
                    ?? tr("L’importazione aggiunge le shortcut del file a quelle che hai già."),
                detailLines: nil
            )
            Button(tr("Importa…"), action: model.importShortcuts)
                .accessibilityLabel(tr("Importa shortcut"))
            Button(tr("Esporta…"), action: model.exportShortcuts)
                .accessibilityLabel(tr("Esporta shortcut"))
        }
        .buttonStyle(CapsuleButtonStyle())
        .disabled(model.store == nil)
        .modifier(SettingCapsule(systemImage: "arrow.up.arrow.down", color: .coral))

        HStack(spacing: 10) {
            CapsuleLabel(
                title: tr("Introduzione"),
                detail: tr("Quella del primo avvio: i tasti, la ricerca e le prime shortcut."),
                detailLines: nil
            )
            Button(tr("Rivedi")) { model.onIntroduction?() }
                .buttonStyle(CapsuleButtonStyle())
        }
        .disabled(model.store == nil)
        .modifier(SettingCapsule(systemImage: "sparkles", color: .pink))

        HStack(spacing: 10) {
            CapsuleLabel(
                title: tr("Ricomincia da capo"),
                detail: tr("Toglie shortcut, appunti, timer e impostazioni, poi chiude l’app. Quando la riapri è come appena installata."),
                detailLines: nil
            )
            Button(tr("Azzera…")) { confirmation.isShown = true }
                .buttonStyle(CapsuleButtonStyle())
        }
        .modifier(SettingCapsule(systemImage: "arrow.counterclockwise", color: .coral))
        .confirmationDialog(tr("Azzerare Shortcut Launcher?"), isPresented: $confirmation.isShown, titleVisibility: .visible) {
            Button(tr("Azzera e chiudi"), role: .destructive) { model.reset() }
            Button(tr("Annulla"), role: .cancel) {}
        } message: {
            Text(resetWarning)
        }
    }

    private var resetWarning: String {
        let files = model.notes.isInOwnFolder
            ? tr("Le shortcut e gli appunti vanno nel Cestino, nella cartella ShortcutLauncherV2: da lì puoi riprenderli.")
            : tr("Le shortcut vanno nel Cestino, nella cartella ShortcutLauncherV2: da lì puoi riprenderle. Gli appunti restano nella cartella che hai scelto.")
        return files + " " + tr("Timer, promemoria e impostazioni invece si perdono.")
    }

    @ViewBuilder
    private var appearance: some View {
        lookAndMotion

        VStack(alignment: .leading, spacing: 6) {
            CapsuleLabel(
                title: tr("Grandezza"),
                detail: tr("Vale per la ricerca, il Terminale e la conversione. Sposta il cursore per vedere un’anteprima."),
                detailLines: nil
            )
            HStack(spacing: 10) {
                Slider(value: $capsuleSize, in: CapsuleSizePreference.range, step: 0.1)
                    .labelsHidden()
                    .accessibilityLabel(tr("Grandezza"))
                    .accessibilityValue(capsulePercentage)
                Text(capsulePercentage)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 40, alignment: .trailing)
            }
            .padding(.bottom, 4)
        }
        .onChange(of: capsuleSize) { _, _ in
            model.terminalCapsule.previewSize()
        }
        .modifier(SettingCapsule(systemImage: "arrow.up.left.and.arrow.down.right", color: .sky))

        Toggle(isOn: $keepConversionMenuOpen) {
            CapsuleLabel(
                title: tr("Mantieni aperto il menu dopo la conversione"),
                detail: tr("Se disattivato, il menu si chiude dopo la prima conversione riuscita."),
                detailLines: nil
            )
        }
        .modifier(SettingCapsule(systemImage: "arrow.triangle.2.circlepath", color: .coral))
    }

    @ViewBuilder
    private var lookAndMotion: some View {
        HStack(spacing: 10) {
            CapsuleLabel(
                title: tr("Colori"),
                detail: tr("Nelle finestre, solo nelle icone, o tutto scuro."),
                detailLines: nil
            )
            ChoiceMenu(
                label: tr("Colori"),
                selection: Binding(get: { look }, set: model.setLook),
                choices: AppLook.allCases,
                title: \.title
            )
        }
        .modifier(SettingCapsule(systemImage: "paintpalette.fill", color: .pink))

        Toggle(isOn: $isAnimated) {
            CapsuleLabel(title: tr("Animazioni"), detail: motionDetail, detailLines: nil)
        }
        .modifier(SettingCapsule(systemImage: "sparkles", color: .sun))
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 22) {
            section(tr("Ricerca rapida")) {
                HStack(spacing: 10) {
                    CapsuleLabel(
                        title: tr("Cerca e avvia una shortcut"),
                        detail: model.quickSearchIsActive
                            ? tr("Si apre al cursore: scrivi il nome e premi Invio.")
                            : tr("Questa hotkey è già usata: scegline un’altra."),
                        detailLines: nil
                    )
                    HotKeyButton(
                        name: tr("Hotkey della ricerca"),
                        hotKey: model.quickSearchHotKey,
                        recorder: model.quickSearchRecorder,
                        record: model.recordQuickSearchHotKey
                    )
                }
                .modifier(SettingCapsule(systemImage: "keyboard.fill", color: .sky))
            }

            section(tr("Ricerca magica")) {
                HStack(spacing: 10) {
                    CapsuleLabel(title: tr("Motore di ricerca"))
                    ChoiceMenu(
                        label: tr("Motore di ricerca"),
                        selection: $searchEngine,
                        choices: SearchEngine.allCases,
                        title: \.title
                    )
                }
                .modifier(SettingCapsule(systemImage: "globe", color: .sky))

                Toggle(isOn: $searchCalculates) {
                    CapsuleLabel(
                        title: tr("Calcoli e unità di misura"),
                        detail: tr("Scrivi 12*8, √16, 15% di 80 o 10 km in miglia. Invio copia il risultato."),
                        detailLines: nil
                    )
                }
                .modifier(SettingCapsule(systemImage: "function", color: .sun))

                Toggle(isOn: Binding(get: { searchFindsFiles }, set: model.setSearchFindsFiles)) {
                    CapsuleLabel(title: tr("File e cartelle"), detail: filesDetail, detailLines: nil)
                }
                .modifier(SettingCapsule(systemImage: "folder.fill", color: .sun))

                if searchFindsFiles {
                    HStack(spacing: 10) {
                        CapsuleLabel(
                            title: tr("Apri un file nella sua app"),
                            detail: tr("Invio mostra il file nella capsula. Questa combinazione lo apre fuori."),
                            detailLines: nil
                        )
                        HotKeyButton(
                            name: tr("Apri un file nella sua app"),
                            hotKey: model.openFileHotKey,
                            recorder: model.openFileRecorder,
                            record: model.recordOpenFileHotKey
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "arrow.up.forward.app.fill", color: .sun))
                }
            }

            section(tr("Timer")) {
                Toggle(isOn: $searchStartsTimers) {
                    CapsuleLabel(
                        title: tr("Timer nella ricerca magica"),
                        detail: tr("Scrivi timer 10 min pasta per avviarne uno, o solo timer per vederli e toglierli. Con sveglio 2 ore il Mac non si spegne da solo."),
                        detailLines: nil
                    )
                }
                .modifier(SettingCapsule(systemImage: "timer", color: .coral))

                HStack(spacing: CapsuleStyle.spacing) {
                    CapsuleLabel(
                        title: tr("Suoneria"),
                        detail: tr("Suona per un minuto, o finché non la fermi."),
                        detailLines: nil
                    )
                    Button { TimerSound.play(timerSound) } label: { Image(systemName: "play.fill") }
                        .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
                        .disabled(timerSound == TimerSound.silent)
                        .help(tr("Ascolta la suoneria"))
                        .accessibilityLabel(tr("Ascolta la suoneria"))
                    ChoiceMenu(
                        label: tr("Suoneria"),
                        selection: Binding(get: { timerSound }, set: { sound in
                            timerSound = sound
                            TimerSound.play(sound)
                        }),
                        choices: TimerSound.all() + [TimerSound.silent],
                        title: TimerSound.title
                    )
                }
                .modifier(SettingCapsule(systemImage: "bell.fill", color: .coral))
            }

            section(tr("Musica")) {
                Toggle(isOn: $searchControlsMusic) {
                    CapsuleLabel(
                        title: tr("Musica nella ricerca magica"),
                        detail: tr("Scrivi musica per vedere cosa suona, in qualsiasi app. Invio mette in pausa, ← e → cambiano brano, ⌘← e ⌘→ spostano di 10 secondi."),
                        detailLines: nil
                    )
                }
                .modifier(SettingCapsule(systemImage: "music.note", color: .leaf))
            }

            section("Mac") {
                Toggle(isOn: $searchControlsMac) {
                    CapsuleLabel(
                        title: tr("Il Mac nella ricerca magica"),
                        detail: tr("Scrivi chiudi e il nome di un’app, oppure blocca, stop, tema scuro o svuota cestino. Con batteria, disco e ip vedi come sta. Solo mac li mostra tutti."),
                        detailLines: nil
                    )
                }
                .modifier(SettingCapsule(systemImage: "desktopcomputer", color: .sky))
            }

            section(tr("Appunti")) {
                Toggle(isOn: $searchTakesNotes) {
                    CapsuleLabel(
                        title: tr("Appunti nella ricerca magica"),
                        detail: tr("Nella capsula scrivi \" e l’appunto, per esempio \"comprare il latte. Con un’ora, come alle 18, te lo ricorda. Solo \" mostra gli ultimi: Invio apre, ⌘Invio copia."),
                        detailLines: nil
                    )
                }
                .modifier(SettingCapsule(systemImage: "square.and.pencil", color: .sun))

                HStack(spacing: 10) {
                    CapsuleLabel(
                        title: tr("Cartella degli appunti"),
                        detail: (notes.url.path as NSString).abbreviatingWithTildeInPath,
                        detailLines: nil
                    )
                    Button(tr("Scegli…"), action: model.chooseNotesFolder)
                        .buttonStyle(CapsuleButtonStyle())
                }
                .modifier(SettingCapsule(systemImage: "folder.fill", color: .sun))
            }

            section(tr("Parole chiave")) {
                HStack(spacing: 10) {
                    CapsuleLabel(
                        title: tr("Cerca in un sito"),
                        detail: tr("Nella ricerca magica scrivi la parola e poi cosa cercare, per esempio yt gatti."),
                        detailLines: nil
                    )
                    Button(tr("Aggiungi")) { searchKeywords.beginEditing() }
                        .buttonStyle(CapsuleButtonStyle())
                }
                .modifier(SettingCapsule(systemImage: "text.magnifyingglass", color: .pink))

                ForEach(searchKeywords.keywords) { keyword in
                    HStack(spacing: 2) {
                        CapsuleLabel(title: keyword.word, detail: tr("Cerca su \(keyword.title)"))
                        Button { searchKeywords.beginEditing(keyword) } label: { Image(systemName: "pencil") }
                            .help(tr("Modifica \(keyword.word)"))
                            .accessibilityLabel(tr("Modifica \(keyword.word)"))
                        Button { searchKeywords.delete(keyword) } label: { Image(systemName: "trash") }
                            .help(tr("Elimina \(keyword.word)"))
                            .accessibilityLabel(tr("Elimina \(keyword.word)"))
                    }
                    .buttonStyle(CapsuleButtonStyle(kind: .quiet, isRound: true))
                    .modifier(SettingCapsule(systemImage: "link", color: .leaf))
                }
            }
        }
    }

    @ViewBuilder
    private var updates: some View {
        HStack(spacing: CapsuleStyle.spacing) {
            CapsuleLabel(
                title: tr("Versione \(updater.version.description)"),
                detail: updateDetail,
                detailLines: nil
            )
            if let release = updater.release {
                Button(tr("Novità")) { NSWorkspace.shared.open(release.page) }
                    .buttonStyle(CapsuleButtonStyle())
                Button(tr("Aggiorna")) { Task { await updater.install() } }
                    .buttonStyle(CapsuleButtonStyle(kind: .primary))
            } else {
                Button(tr("Controlla ora")) { Task { await updater.check() } }
                    .buttonStyle(CapsuleButtonStyle())
            }
        }
        .disabled(updater.activity != .none)
        .modifier(SettingCapsule(systemImage: "arrow.down.circle.fill", color: .leaf))

        HStack(spacing: 10) {
            CapsuleLabel(
                title: tr("Controlla automaticamente"),
                detail: frequencyDetail,
                detailLines: nil
            )
            ChoiceMenu(
                label: tr("Controlla automaticamente"),
                selection: Binding(get: { updater.frequency }, set: model.setUpdateFrequency),
                choices: UpdateFrequency.allCases,
                title: \.title
            )
        }
        .modifier(SettingCapsule(systemImage: "bell.fill", color: .sky))
    }

    // MARK: Texts

    private var updateDetail: String {
        switch updater.activity {
        case .checking: return tr("Controllo in corso…")
        case .installing: return tr("Scarico e installo l’aggiornamento…")
        case .none: break
        }
        if let problem = updater.problem { return problem.localizedDescription }
        if let release = updater.release {
            return tr("È disponibile la \(release.version.description). Dopo l’aggiornamento l’app si riapre da sola.")
        }
        guard let lastCheck = updater.lastCheck else { return tr("Controlla se c’è una versione più recente.") }
        let date = lastCheck.formatted(
            .dateTime.day().month().hour().minute().locale(Locale(identifier: currentLanguageCode()))
        )
        return tr("È la versione più recente. Ultimo controllo: \(date).")
    }

    private var frequencyDetail: String {
        if updater.frequency == .never {
            tr("L’app controlla solo quando lo chiedi tu.")
        } else if updateNotifications.areRefused {
            tr("Le notifiche sono disattivate: attivale in Impostazioni di Sistema → Notifiche.")
        } else {
            tr("Arriva una notifica quando c’è una nuova versione.")
        }
    }

    private var filesDetail: String {
        searchFindsFiles && model.fileAccessIsRefused
            ? tr("Alcune cartelle sono nascoste: permettile in Impostazioni di Sistema → Privacy e sicurezza → File e cartelle.")
            : tr("Nella capsula scrivi ! e il nome, per esempio !fattura. macOS ti chiede il permesso di vedere le tue cartelle.")
    }

    private var loginDetail: String {
        if model.loginItemNeedsApproval {
            tr("Autorizza l’app in Impostazioni di Sistema → Generali → Elementi login.")
        } else if model.launchesAtLogin {
            tr("L’app verrà aperta automaticamente quando accedi a macOS.")
        } else {
            tr("Attiva per aprire automaticamente l’app quando accedi a macOS.")
        }
    }

    private var motionDetail: String {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? tr("Restano ferme: nelle Impostazioni di Sistema è attivo «Riduci movimento».")
            : tr("Capsule che rimbalzano, tasti che si abbassano, timer che dondolano.")
    }

    private var capsulePercentage: String {
        "\(Int((capsuleSize * 100).rounded()))%"
    }

    // MARK: Layout

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WindowText())
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func rows(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing, content: content)
    }
}

/// One page of the settings, with its icon above its name.
private struct PageButton: View {
    let page: SettingsPage
    let isSelected: Bool
    /// A dot, when the page has something new to say.
    let hasNews: Bool
    let action: () -> Void
    @Environment(\.isOnColor) private var isOnColor
    @StateObject private var hover = CapsuleHover()

    private var fill: Color {
        if isOnColor { return isSelected ? Color(white: 0.03) : .black.opacity(hover.isInside ? 0.1 : 0) }
        return .white.opacity(isSelected ? CapsuleStyle.hoverFillOpacity : hover.isInside ? CapsuleStyle.fillOpacity : 0)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                // On a bright window the color of a page could be the one behind it.
                CapsuleChip(systemImage: page.systemImage, color: page.color, isSelected: isSelected || isOnColor)
                    .overlay(alignment: .topTrailing) {
                        if hasNews {
                            Circle()
                                .fill(.green)
                                .frame(width: 9, height: 9)
                                .offset(x: 2, y: -1)
                        }
                    }
                Text(page.title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(WindowText(kind: .secondary)))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(fill, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .contentShape(.focusEffect, shape)
        .onHover { hover.isInside = $0 }
        .accessibilityLabel(page.title)
        .accessibilityValue(hasNews ? tr("Nuova versione disponibile") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

@MainActor
private final class ResetConfirmation: ObservableObject {
    @Published var isShown = false
}

private struct SettingCapsule: ViewModifier {
    let systemImage: String
    let color: CapsuleColor

    func body(content: Content) -> some View {
        HStack(spacing: 10) {
            CapsuleChip(systemImage: systemImage, color: color)
            content
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, CapsuleStyle.inset)
        .frame(minHeight: CapsuleStyle.rowHeight)
        .modifier(CapsuleRowSurface())
    }
}
