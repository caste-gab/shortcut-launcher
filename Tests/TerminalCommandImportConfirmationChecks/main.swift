import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func terminalShortcut(_ name: String, _ command: String, keyCode: UInt16) -> ShortcutDefinition {
    ShortcutDefinition(
        name: name,
        action: .runTerminalCommand(command: command),
        hotKey: ShortcutHotKey(keyCode: keyCode, modifiers: .command)
    )
}

@main
enum TerminalCommandImportConfirmationChecks {
    static func main() {
        let ordinaryShortcut = ShortcutDefinition(
            name: "Website",
            action: .openWebsite(url: "https://example.com"),
            hotKey: ShortcutHotKey(keyCode: 20, modifiers: .command)
        )
        check(
            TerminalCommandImportConfirmation.preview(for: [ordinaryShortcut]) == nil,
            "ordinary imports do not produce a terminal warning"
        )

        let singlePreview = TerminalCommandImportConfirmation.preview(for: [
            terminalShortcut("Print greeting", "printf 'Hello'", keyCode: 21)
        ])
        check(
            singlePreview?.contains("1 shortcut con Comando Terminale") == true
                && singlePreview?.contains("non verrà eseguito") == true
                && singlePreview?.contains("premi Invio") == true
                && singlePreview?.contains("i permessi del tuo utente") == true
                && singlePreview?.contains("Print greeting") == true
                && singlePreview?.contains("printf 'Hello'") == true,
            "terminal import preview explains draft behavior, permissions, and command"
        )

        let longCommand = String(repeating: "x", count: 210)
        let longPreview = TerminalCommandImportConfirmation.preview(for: [
            terminalShortcut("Long command", longCommand, keyCode: 22)
        ])
        check(
            longPreview?.contains(String(repeating: "x", count: 200) + "…") == true
                && longPreview?.contains(String(repeating: "x", count: 201)) == false,
            "terminal import preview truncates each command at 200 characters"
        )

        let manyCommands = (1...6).map {
            terminalShortcut("Terminal \($0)", "printf \($0)", keyCode: UInt16(30 + $0))
        }
        let manyPreview = TerminalCommandImportConfirmation.preview(for: manyCommands)
        check(
            manyPreview?.contains("Terminal 5") == true
                && manyPreview?.contains("Terminal 6") == false
                && manyPreview?.contains("e 1 altri comandi Terminale") == true,
            "terminal import preview lists five commands and counts the rest"
        )
    }
}
