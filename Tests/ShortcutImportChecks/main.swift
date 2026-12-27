import AppKit
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        print("FAIL: \(message)")
        exit(1)
    }
    print("PASS: \(message)")
}

func shortcut(
    _ name: String, _ action: ShortcutAction = .openWebsite(url: "https://example.com"),
    key: UInt16 = 40, _ modifiers: ShortcutModifiers = [.command, .option], label: String = ""
) -> ShortcutDefinition {
    ShortcutDefinition(name: name, action: action, hotKey: ShortcutHotKey(keyCode: key, modifiers: modifiers, keyLabel: label))
}

func details(_ shortcuts: ShortcutDefinition...) -> String { ShortcutImport(shortcuts).details }

// Everything in the file is shown
let everything = details(
    shortcut("Mail", .openApplication(path: "/Applications/Mail.app")),
    shortcut("Site", .openWebsite(url: "https://example.com/a")),
    shortcut("Report", .openItem(path: "/tmp/other/report.command")),
    shortcut("Work", .openTogether([.openItem(path: "/tmp/first.command"), .openWebsite(url: "https://example.com/second")])),
    shortcut("Greeting", .runTerminalCommand(command: "printf 'Hello'\nls"))
)
for text in [
    "Mail", "/Applications/Mail.app", "https://example.com/a", "/tmp/other/report.command", "/tmp/first.command",
    "https://example.com/second", "Greeting", "printf 'Hello'\nls", "⌘ ⌥"
] {
    check(everything.contains(text), "The list has \(text.debugDescription)")
}
let many = (1...30).map { shortcut("Number \($0)", .runTerminalCommand(command: "echo \($0) " + String(repeating: "x", count: 900) + "end\($0)")) }
let manyDetails = ShortcutImport(many).details
check((1...30).allSatisfy { manyDetails.contains("end\($0)") }, "Every command is there until its end, also with many and long ones")

// Nothing hides
let pushed = details(shortcut("Long", .runTerminalCommand(command: "echo hi" + String(repeating: " ", count: 250) + "; echo hidden")))
check(pushed.contains("250") && pushed.contains("; echo hidden") && !pushed.contains(String(repeating: " ", count: 20)), "Many spaces do not push the rest away")
let lines = details(shortcut("Lines", .runTerminalCommand(command: "echo hi" + String(repeating: "\n", count: 400) + "echo hidden")))
check(lines.contains("400") && lines.filter(\.isNewline).count < 10, "Many empty lines do not either")
let reversed = details(shortcut("Safe\u{202E}txt", .runTerminalCommand(command: "echo \u{200B}a\u{1B}[8m\u{3164}")))
check(["\\u{202E}", "\\u{200B}", "\\u{1B}", "\\u{3164}"].allSatisfy(reversed.contains), "Signs that hide or turn the text are written out")
check(!reversed.unicodeScalars.contains { [0x202E, 0x200B, 0x1B, 0x3164].contains($0.value) }, "The signs themselves are not in the list")
check(details(shortcut("One\n⌘ K  Two")).contains("One\\u{A}⌘ K  Two"), "A name cannot look like another shortcut")
check(details(shortcut("Caffè ❤️ 👩‍💻", .runTerminalCommand(command: "ls\tà"))).contains("Caffè ❤️ 👩‍💻"), "Accents and emoji stay as they are")

// Hotkeys
let typed = ShortcutImport([shortcut("Trick", key: 9, [.command, .option], label: "K")])
let real = typed.accepted[0].hotKey.keyLabel
check(real != "K" && !real.isEmpty && typed.details.contains(typed.accepted[0].hotKey.displayText), "The list has the real key, not the one the file says")
func isRefused(_ key: UInt16, _ modifiers: ShortcutModifiers) -> Bool {
    let list = ShortcutImport([shortcut("Key", key: key, modifiers)])
    return list.accepted.isEmpty && list.refused.count == 1
}
let taken: [(String, UInt16, ShortcutModifiers)] = [
    ("⌘Tab", 48, .command), ("⌘Space", 49, .command), ("⌘⇧3", 20, [.command, .shift]), ("⌘⇧4", 21, [.command, .shift]),
    ("⌘⇧5", 23, [.command, .shift]), ("⌘⌥Esc", 53, [.command, .option]), ("⌃←", 123, .control), ("⇧A", 0, .shift), ("⇧Space", 49, .shift)
]
for (name, key, modifiers) in taken { check(isRefused(key, modifiers), "A file cannot take \(name)") }
// The letters are where the keyboard in use has them.
let codes = Dictionary((UInt16(0)...50).map { (ShortcutHotKey(keyCode: $0, modifiers: .command).onThisKeyboard.keyLabel, $0) }, uniquingKeysWith: { first, _ in first })
for letter in ["A", "C", "V", "X", "Z", "S", "Q", "W", ","] {
    check(codes[letter].map { isRefused($0, .command) } == true, "A file cannot take ⌘\(letter)")
}
check(codes["Q"].map { isRefused($0, [.command, .control]) } == true, "A file cannot take ⌃⌘Q")
let free: [(String, UInt16, ShortcutModifiers)] = [
    ("⌘⌥Space", 49, [.command, .option]), ("⌘⇧Space", 49, [.command, .shift]), ("⌥Space", 49, .option), ("⇧F5", 96, .shift),
    ("⌘F5", 96, .command), ("⌘1", 18, .command), ("⌃⌥→", 124, [.control, .option])
]
for (name, key, modifiers) in free { check(!isRefused(key, modifiers), "A file can use \(name)") }
let mixed = ShortcutImport([shortcut("Good", key: 18, .command), shortcut("Bad", key: 49, .command)])
check(mixed.accepted.map(\.name) == ["Good"] && mixed.refused.map(\.name) == ["Bad"], "The others are imported all the same")
let parts = mixed.details.components(separatedBy: "Bad")
check(parts.count == 2 && parts[0].contains("Good") && parts[0].contains("Non importate"), "The list says which are left out, after the others")
check(ShortcutImport([shortcut("Odd", key: 60_000, .command)]).accepted.count == 1, "A key that does not exist is not a problem")

// The question
let withCommand = ShortcutImport([shortcut("Command", .runTerminalCommand(command: "ls"))])
check(withCommand.warning.contains("premi Invio") && withCommand.warning.contains("i permessi del tuo utente"), "With a command the question explains when it runs and what it can do")
check(!ShortcutImport([shortcut("Site")]).warning.contains("Terminale"), "Without commands it does not speak of them")
let nothing = ShortcutImport([shortcut("Bad", key: 49, .command)]).alert()
check(nothing.messageText == "Nessuna shortcut da importare" && !nothing.buttons.contains { $0.title == "Importa" }, "With nothing to add there is nothing to confirm")
if CommandLine.arguments.count > 1 {
    let alert = ShortcutImport([
        shortcut("Apri tutto", .openTogether([.openApplication(path: "/Applications/Mail.app"), .openWebsite(url: "https://example.com")])),
        shortcut("Spazio libero", .runTerminalCommand(command: "df -h" + String(repeating: " ", count: 250) + "; echo nascosto"), key: 2),
        shortcut("Incolla", key: codes["V"] ?? 9, .command)
    ]).alert()
    alert.layout()
    let view = alert.window.contentView!.superview!
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
