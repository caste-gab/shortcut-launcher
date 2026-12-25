import AppKit
import ShortcutCore

enum TerminalCommandImportConfirmation {
    static func preview(for shortcuts: [ShortcutDefinition]) -> String? {
        let commands = shortcuts.compactMap { shortcut -> (name: String, command: String)? in
            guard case .runTerminalCommand(let command) = shortcut.action else { return nil }
            return (shortcut.name, command)
        }
        guard !commands.isEmpty else { return nil }

        let previews = commands.prefix(5).map { shortcut in
            let command = String(shortcut.command.prefix(200))
                + (shortcut.command.count > 200 ? "…" : "")
            return "\(shortcut.name)\n\(command)"
        }
        let omitted = commands.count - previews.count
        let remainder = omitted > 0 ? tr("… e \(omitted) altri comandi Terminale.") : nil
        return [
            tr("Il file contiene \(commands.count) shortcut con Comando Terminale. Il testo importato comparirà come bozza nella capsula: non verrà eseguito finché non premi Invio. Se lo esegui, userà i permessi del tuo utente. Importa solo da una fonte attendibile."),
            previews.joined(separator: "\n\n"),
            remainder
        ]
        .compactMap { $0 }
        .joined(separator: "\n\n")
    }

    @MainActor
    static func confirm(_ shortcuts: [ShortcutDefinition]) -> Bool {
        guard let preview = preview(for: shortcuts) else { return true }
        let alert = NSAlert()
        alert.window.appearance = CapsuleStyle.appearance
        alert.alertStyle = .warning
        alert.messageText = tr("Il file contiene comandi Terminale")
        alert.informativeText = preview
        alert.addButton(withTitle: tr("Importa comandi"))
        alert.addButton(withTitle: tr("Annulla"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
