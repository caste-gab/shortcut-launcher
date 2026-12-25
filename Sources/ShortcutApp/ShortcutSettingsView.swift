import AppKit
import ShortcutCore
import SwiftUI

struct ShortcutSettingsView: View {
    @ObservedObject var model: ShortcutAppModel
    @AppStorage(DockIconPreference.key) private var showAppInDock = true
    @AppStorage(ConversionMenuPreference.key) private var keepConversionMenuOpen = true
    @AppStorage(AppLanguage.key) private var language = AppLanguage.automatic
    @AppStorage(SearchEngine.key) private var searchEngine = SearchEngine.google
    @AppStorage(TerminalCapsulePreference.key) private var terminalCapsuleScale = 1.0

    static let width: CGFloat = 480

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

                section(tr("Ricerca sul web")) {
                    HStack(spacing: 10) {
                        CapsuleLabel(
                            title: tr("Motore di ricerca"),
                            detail: tr("Lo usano le shortcut con l’azione «Cerca app e web»."),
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
