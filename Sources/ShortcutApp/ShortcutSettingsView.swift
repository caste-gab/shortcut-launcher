import AppKit
import ShortcutCore
import SwiftUI

struct ShortcutSettingsView: View {
    @ObservedObject private var model: ShortcutAppModel
    @ObservedObject private var updater: AppUpdater
    @ObservedObject private var updateNotifications: UpdateNotifications
    @ObservedObject private var searchKeywords: SearchKeywordList
    @AppStorage(DockIconPreference.key) private var showAppInDock = true
    @AppStorage(HotKeyHidePreference.key) private var hotKeyHidesApp = true
    @AppStorage(ConversionMenuPreference.key) private var keepConversionMenuOpen = true
    @AppStorage(AppLanguage.key) private var language = AppLanguage.automatic
    @AppStorage(SearchEngine.key) private var searchEngine = SearchEngine.google
    @AppStorage(SearchOptions.calculationsKey) private var searchCalculates = true
    @AppStorage(SearchOptions.filesKey) private var searchFindsFiles = false
    @AppStorage(TerminalCapsulePreference.key) private var terminalCapsuleScale = 1.0

    static let width: CGFloat = 480

    init(model: ShortcutAppModel) {
        self.model = model
        updater = model.updater
        updateNotifications = model.updateNotifications
        searchKeywords = model.searchKeywords
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section(tr("Generali")) {
                    Toggle(isOn: $showAppInDock) {
                        CapsuleLabel(title: tr("Mostra nel Dock"))
                    }
                    .onChange(of: showAppInDock) { _, showInDock in
                        NSApplication.shared.setActivationPolicy(
                            DockIconPreference.activationPolicy(showInDock: showInDock)
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "dock.rectangle"))

                    Toggle(isOn: Binding(
                        get: { model.launchesAtLogin },
                        set: model.setLaunchAtLogin
                    )) {
                        CapsuleLabel(title: tr("Avvia al login"), detail: loginDetail, detailLines: nil)
                    }
                    .modifier(SettingCapsule(systemImage: "power"))

                    Toggle(isOn: $hotKeyHidesApp) {
                        CapsuleLabel(
                            title: tr("Stesso tasto per nascondere"),
                            detail: tr("Se l’app è già davanti, la sua hotkey la nasconde."),
                            detailLines: nil
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "eye.slash.fill"))
                }

                section(tr("Aggiornamenti")) {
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
                    .modifier(SettingCapsule(systemImage: "arrow.down.circle.fill"))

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
                    .modifier(SettingCapsule(systemImage: "bell.fill"))
                }

                section(tr("Lingua")) {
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
                    .modifier(SettingCapsule(systemImage: "character.bubble.fill"))
                }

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
                    .modifier(SettingCapsule(systemImage: "magnifyingglass"))
                }

                section(tr("Ricerca magica")) {
                    HStack(spacing: 10) {
                        CapsuleLabel(
                            title: tr("Motore di ricerca"),
                            detail: tr("Lo usano le shortcut con l’azione «Ricerca magica»."),
                            detailLines: nil
                        )
                        ChoiceMenu(
                            label: tr("Motore di ricerca"),
                            selection: $searchEngine,
                            choices: SearchEngine.allCases,
                            title: \.title
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "globe"))

                    Toggle(isOn: $searchCalculates) {
                        CapsuleLabel(
                            title: tr("Calcoli e unità di misura"),
                            detail: tr("Scrivi 12*8, √16, 15% di 80 o 10 km in miglia. Invio copia il risultato."),
                            detailLines: nil
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "function"))

                    Toggle(isOn: Binding(get: { searchFindsFiles }, set: model.setSearchFindsFiles)) {
                        CapsuleLabel(title: tr("File e cartelle"), detail: filesDetail, detailLines: nil)
                    }
                    .modifier(SettingCapsule(systemImage: "folder.fill"))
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
                    .modifier(SettingCapsule(systemImage: "text.magnifyingglass"))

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
                        .modifier(SettingCapsule(systemImage: "link"))
                    }
                }

                section(tr("Conversione file")) {
                    Toggle(isOn: $keepConversionMenuOpen) {
                        CapsuleLabel(
                            title: tr("Mantieni aperto il menu dopo la conversione"),
                            detail: tr("Se disattivato, il menu si chiude dopo la prima conversione riuscita."),
                            detailLines: nil
                        )
                    }
                    .modifier(SettingCapsule(systemImage: "arrow.triangle.2.circlepath"))
                }

                section(tr("Comando Terminale")) {
                    HStack(spacing: 10) {
                        CapsuleLabel(
                            title: tr("Dimensione capsula"),
                            detail: tr("Sposta il cursore per vedere un’anteprima."),
                            detailLines: nil
                        )
                        Slider(value: $terminalCapsuleScale, in: TerminalCapsulePreference.range, step: 0.1)
                            .labelsHidden()
                            .frame(width: 130)
                            .accessibilityLabel(tr("Dimensione capsula"))
                            .accessibilityValue(terminalCapsulePercentage)
                        Text(terminalCapsulePercentage)
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 40, alignment: .trailing)
                    }
                    .onChange(of: terminalCapsuleScale) { _, _ in
                        model.terminalCapsule.previewSize()
                    }
                    .modifier(SettingCapsule(systemImage: "terminal.fill"))
                }

                section(tr("Importa ed esporta")) {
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
                    .modifier(SettingCapsule(systemImage: "arrow.up.arrow.down"))
                }

                section(tr("Tasti rapidi")) {
                    HStack(spacing: 10) {
                        CapsuleLabel(
                            title: tr("Apri impostazioni"),
                            detail: tr("Le hotkey delle shortcut funzionano mentre l’app è aperta."),
                            detailLines: nil
                        )
                        CapsuleKeys(text: "⌘ ,")
                    }
                    .accessibilityElement(children: .combine)
                    .modifier(SettingCapsule(systemImage: "keyboard.fill"))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .toggleStyle(.switch)
        .tint(.green)
        .frame(width: Self.width)
        .background(CapsuleWindowBackground())
        .sheet(item: $searchKeywords.editor) { editor in
            SearchKeywordEditorView(
                editor: editor,
                onSave: searchKeywords.saveEditor,
                onCancel: { searchKeywords.editor = nil }
            )
            .presentationBackground { CapsuleWindowBackground() }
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

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var terminalCapsulePercentage: String {
        "\(Int((terminalCapsuleScale * 100).rounded()))%"
    }
}

private struct SettingCapsule: ViewModifier {
    let systemImage: String

    func body(content: Content) -> some View {
        HStack(spacing: 10) {
            CapsuleChip(systemImage: systemImage)
            content
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .padding(.vertical, CapsuleStyle.inset)
        .frame(minHeight: CapsuleStyle.rowHeight)
        .modifier(CapsuleRowSurface())
    }
}
