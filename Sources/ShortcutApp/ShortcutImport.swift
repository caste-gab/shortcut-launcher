import AppKit
import ShortcutCore

/// The shortcuts in a file, which somebody else may have made: the user sees all of it before anything is added.
struct ShortcutImport {
    let accepted: [ShortcutDefinition]
    /// Those that would take away keys that macOS or every app needs.
    let refused: [ShortcutDefinition]

    init(_ shortcuts: [ShortcutDefinition]) {
        let shortcuts = shortcuts.map { shortcut in
            var shortcut = shortcut
            shortcut.hotKey = shortcut.hotKey.onThisKeyboard
            return shortcut
        }
        accepted = shortcuts.filter { !$0.hotKey.isNeededElsewhere }
        refused = shortcuts.filter(\.hotKey.isNeededElsewhere)
    }

    var details: String {
        var parts = accepted.map(Self.describe)
        if !refused.isEmpty {
            parts.append(tr("Non importate, perché usano tasti che servono a macOS e alle altre app:"))
            parts += refused.map(Self.describe)
        }
        return parts.joined(separator: "\n\n")
    }

    var warning: String {
        let commands = accepted.count { if case .runTerminalCommand = $0.action { true } else { false } }
        return commands > 0
            ? tr("Il file contiene \(commands) shortcut con Comando Terminale. Il testo importato comparirà come bozza nella capsula: non verrà eseguito finché non premi Invio. Se lo esegui, userà i permessi del tuo utente. Importa solo da una fonte attendibile.")
            : tr("Controlla cosa aprono e con quali tasti. Importa solo da una fonte attendibile.")
    }

    @MainActor
    func confirm() -> Bool {
        alert().runModal() == .alertFirstButtonReturn && !accepted.isEmpty
    }

    @MainActor
    func alert() -> NSAlert {
        let list = NSTextView.scrollableTextView()
        list.frame = NSRect(x: 0, y: 0, width: 460, height: 240)
        list.borderType = .lineBorder
        if let text = list.documentView as? NSTextView {
            text.string = details
            text.isEditable = false
            text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            text.textContainerInset = NSSize(width: 6, height: 8)
        }
        let alert = NSAlert()
        alert.window.appearance = CapsuleStyle.appearance
        alert.accessoryView = list
        guard !accepted.isEmpty else {
            alert.messageText = tr("Nessuna shortcut da importare")
            return alert
        }
        alert.messageText = accepted.count == 1 ? tr("Importare 1 shortcut?") : tr("Importare \(accepted.count) shortcut?")
        alert.informativeText = warning
        alert.addButton(withTitle: tr("Importa"))
        alert.addButton(withTitle: tr("Annulla"))
        return alert
    }

    private static func describe(_ shortcut: ShortcutDefinition) -> String {
        "\(shortcut.hotKey.displayText)  \(visible(shortcut.name))\n\(describe(shortcut.action))"
    }

    private static func describe(_ action: ShortcutAction) -> String {
        switch action {
        case .openApplication(let path): tr("Apri app · \(visible(path))")
        case .openWebsite(let url): tr("Apri sito · \(visible(url))")
        case .openItem(let path): tr("Apri file/cartella · \(visible(path))")
        case .openTogether(let actions): tr("Apri insieme · \("\n" + actions.map { "- " + describe($0) }.joined(separator: "\n"))")
        case .openDefaultBrowser: tr("Apri browser")
        case .searchWeb: tr("Ricerca magica")
        case .convertFile: tr("Converti file")
        case .controlMusic: tr("Musica")
        case .runTerminalCommand(let command): tr("Comando Terminale") + "\n" + visible(command, hasLines: true)
        }
    }

    /// Writes out what would hide something: signs that nobody sees or that turn the text around, and empty
    /// spaces long enough to push the rest out of sight.
    private static func visible(_ text: String, hasLines: Bool = false) -> String {
        var result = ""
        var space = String.UnicodeScalarView()
        func endSpace() {
            result += space.count < 8 ? String(space) : tr("[\(space.count) spazi]")
            space = .init()
        }
        for scalar in text.unicodeScalars {
            let isBreak = scalar.properties.generalCategory == .control || scalar == "\u{2028}" || scalar == "\u{2029}"
            if hasLines ? scalar.properties.isWhitespace : scalar.properties.isWhitespace && !isBreak {
                space.append(scalar)
                continue
            }
            endSpace()
            result += isHidden(scalar) ? "\\u{\(String(scalar.value, radix: 16, uppercase: true))}" : String(scalar)
        }
        endSpace()
        return result
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        // The two signs that join emoji and give them color.
        guard scalar != "\u{200D}", scalar != "\u{FE0F}" else { return false }
        return scalar.properties.isDefaultIgnorableCodePoint
            || [.control, .format, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator]
                .contains(scalar.properties.generalCategory)
    }
}

extension ShortcutHotKey {
    /// The same keys with the name they have on this keyboard: a file could call them something else.
    var onThisKeyboard: ShortcutHotKey {
        let press = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        press?.flags = modifiers.contains(.shift) ? .maskShift : []
        let label = press.flatMap(NSEvent.init(cgEvent:))?.charactersIgnoringModifiers?.uppercased() ?? ""
        return ShortcutHotKey(keyCode: keyCode, modifiers: modifiers, keyLabel: label)
    }

    /// Whether macOS or every app needs these keys. The user can choose them by hand, a file cannot.
    fileprivate var isNeededElsewhere: Bool {
        let tab: UInt16 = 48, space: UInt16 = 49, delete: UInt16 = 51, escape: UInt16 = 53
        let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        switch modifiers {
        // Shift alone writes capital letters and selects the text.
        case .shift: return !functionKeys.contains(keyCode)
        case .command:
            return ["A", "C", "F", "H", "M", "N", "O", "P", "Q", "S", "T", "V", "W", "X", "Z", ","].contains(keyLabel)
                || [tab, space, delete].contains(keyCode)
        // Undoing, logging out, and pictures of the screen: 3, 4, and 5.
        case [.command, .shift]: return ["Z", "Q"].contains(keyLabel) || [tab, 20, 21, 23].contains(keyCode)
        case [.command, .option]: return keyCode == escape
        case [.command, .control]: return keyLabel == "Q"
        // Stopping a command in a terminal, and moving between desktops.
        case .control: return ["C", "D", "Z"].contains(keyLabel) || (123...126).contains(keyCode)
        default: return false
        }
    }
}
