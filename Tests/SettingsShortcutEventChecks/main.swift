import AppKit
import ShortcutCore

final class BackgroundMenuTarget: NSObject {
    @objc func openMainWindow(_ sender: Any?) {}
    @objc func openSettings(_ sender: Any?) {}
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func event(
    modifiers: NSEvent.ModifierFlags,
    characters: String,
    ignoringModifiers: String,
    keyCode: UInt16
) -> NSEvent {
    NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: modifiers,
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: characters,
        charactersIgnoringModifiers: ignoringModifiers,
        isARepeat: false,
        keyCode: keyCode
    )!
}

check(
    settingsShortcutMatches(event(
        modifiers: .command,
        characters: ",",
        ignoringModifiers: ",",
        keyCode: 43
    )),
    "Command+comma is recognized"
)
check(
    !settingsShortcutMatches(event(
        modifiers: .command,
        characters: ";",
        ignoringModifiers: ";",
        keyCode: 41
    )),
    "Command+semicolon is not the Settings shortcut"
)
check(
    !settingsShortcutMatches(event(
        modifiers: .command,
        characters: "è",
        ignoringModifiers: "è",
        keyCode: 14
    )),
    "Command+è is not the Settings shortcut"
)
check(
    !settingsShortcutMatches(event(
        modifiers: [.command, .option],
        characters: ",",
        ignoringModifiers: ",",
        keyCode: 41
    )),
    "option-modified chord is not intercepted"
)
check(
    !settingsShortcutMatches(event(
        modifiers: [],
        characters: ",",
        ignoringModifiers: ",",
        keyCode: 41
    )),
    "unmodified comma is not intercepted"
)
let settingsMenuItem = makeSettingsMenuItem(
    action: #selector(NSApplication.terminate(_:)),
    target: NSApplication.shared
)
check(
    settingsMenuItem.title == "Impostazioni… ⌘,"
        && settingsMenuItem.keyEquivalent.isEmpty,
    "menu displays ⌘, without a layout-dependent native key equivalent"
)
let windowMenu = makeWindowMenu()
check(
    windowMenu.title == "Finestra"
        && windowMenu.items.count == 1
        && windowMenu.items[0].title == "Chiudi finestra"
        && windowMenu.items[0].action == #selector(NSWindow.performClose(_:))
        && windowMenu.items[0].keyEquivalent == "w"
        && windowMenu.items[0].keyEquivalentModifierMask == NSEvent.ModifierFlags.command
        && windowMenu.items[0].target == nil,
    "Window menu closes the active window with Command+W"
)

let menuTarget = BackgroundMenuTarget()
let backgroundMenuIsCorrect = MainActor.assumeIsolated {
    let backgroundMenu = makeBackgroundMenu(
        target: menuTarget,
        openMainAction: #selector(BackgroundMenuTarget.openMainWindow(_:)),
        settingsAction: #selector(BackgroundMenuTarget.openSettings(_:))
    )
    return backgroundMenu.items.count == 4
        && backgroundMenu.items[0].title == "Apri Shortcut Launcher"
        && backgroundMenu.items[0].target === menuTarget
        && backgroundMenu.items[0].action == #selector(BackgroundMenuTarget.openMainWindow(_:))
        && backgroundMenu.items[1].title == "Impostazioni…"
        && backgroundMenu.items[1].target === menuTarget
        && backgroundMenu.items[1].action == #selector(BackgroundMenuTarget.openSettings(_:))
        && backgroundMenu.items[2].isSeparatorItem
        && backgroundMenu.items[3].title == "Esci"
        && backgroundMenu.items[3].action == #selector(NSApplication.terminate(_:))
        && backgroundMenu.items[3].target === NSApplication.shared
}
check(
    backgroundMenuIsCorrect,
    "background menu opens the app or settings and can quit"
)

let suiteName = "BackgroundMenuChecks-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suiteName)!
defer { defaults.removePersistentDomain(forName: suiteName) }
check(
    DockIconPreference.value(from: defaults),
    "Dock icon is enabled by default"
)
defaults.set(false, forKey: DockIconPreference.key)
check(
    !DockIconPreference.value(from: defaults),
    "Dock icon preference persists as disabled"
)
check(
    DockIconPreference.activationPolicy(showInDock: true) == .regular
        && DockIconPreference.activationPolicy(showInDock: false) == .accessory,
    "Dock visibility maps to the correct app activation policy"
)

check(
    ConversionMenuPreference.value(from: defaults),
    "conversion menu stays open after conversion by default"
)
defaults.set(false, forKey: ConversionMenuPreference.key)
check(
    !ConversionMenuPreference.value(from: defaults),
    "conversion menu close-after-conversion preference persists"
)

check(
    CapsuleSizePreference.value(from: defaults) == 1,
    "the capsules have their normal size by default"
)
// The name of the first version, when only the Terminal capsule had a size: the choice must not be lost.
defaults.set(1.5, forKey: "terminalCapsuleScale")
check(
    CapsuleSizePreference.value(from: defaults) == 1.5,
    "the size of the capsules persists"
)
defaults.set(40.0, forKey: CapsuleSizePreference.key)
check(
    CapsuleSizePreference.value(from: defaults) == CapsuleSizePreference.range.upperBound,
    "an out-of-range size is limited to the largest one"
)

check(OpenFileHotKey.value(from: defaults).displayText == "⌘ L", "a file is opened in its app with Command-L by default")
let ownPreview = ShortcutHotKey(keyCode: 35, modifiers: [.command, .option], keyLabel: "P")
OpenFileHotKey.save(ownPreview, to: defaults)
check(OpenFileHotKey.value(from: defaults).displayText == ownPreview.displayText, "the hotkey that opens a file persists")
defaults.set(Data("rotto".utf8), forKey: OpenFileHotKey.key)
check(OpenFileHotKey.value(from: defaults) == OpenFileHotKey.initial, "one that cannot be read gives way to the first")
let neededKeys: [ShortcutHotKey] = [
    .init(keyCode: 36, modifiers: .command, keyLabel: "\r"), .init(keyCode: 51, modifiers: .command, keyLabel: "\u{7F}"), .init(keyCode: 125, modifiers: .option),
    .init(keyCode: 9, modifiers: .command, keyLabel: "V"), .init(keyCode: 6, modifiers: [.command, .shift], keyLabel: "Z"), .init(keyCode: 0, modifiers: .shift, keyLabel: "A")
]
let otherKeys: [ShortcutHotKey] = [
    OpenFileHotKey.initial, ownPreview, .init(keyCode: 49, modifiers: .option, keyLabel: " "), .init(keyCode: 9, modifiers: [.command, .option], keyLabel: "V"), .init(keyCode: 48, modifiers: .control, keyLabel: "\t")
]
check(!neededKeys.contains(where: OpenFileHotKey.isFree) && otherKeys.allSatisfy(OpenFileHotKey.isFree), "the keys of the text and of the list cannot be taken")
