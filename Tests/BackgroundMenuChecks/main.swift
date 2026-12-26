import AppKit
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
final class MenuTarget: NSObject {
    var ran: [UUID] = []
    var searches = 0
    var updates = 0
    @objc func openMain(_ sender: Any?) {}
    @objc func openSettings(_ sender: Any?) {}
    @objc func search(_ sender: Any?) { searches += 1 }
    @objc func update(_ sender: Any?) { updates += 1 }
    @objc func timers(_ sender: Any?) {}
    @objc func run(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { ran.append(id) }
    }
}

@MainActor
func runChecks() {
    _ = NSApplication.shared
    let target = MenuTarget()
    let menu = makeBackgroundMenu(
        target: target,
        openMainAction: #selector(MenuTarget.openMain(_:)),
        settingsAction: #selector(MenuTarget.openSettings(_:))
    )
    let baseTitles = menu.items.map(\.title)
    let searchHotKey = ShortcutHotKey(keyCode: 49, modifiers: [.command, .shift], keyLabel: " ")
    func update(_ shortcuts: [ShortcutDefinition], searchHotKey: ShortcutHotKey?, newVersion: String? = nil, timers: Int = 0) {
        updateBackgroundMenu(
            menu,
            shortcuts: shortcuts,
            searchHotKey: searchHotKey,
            newVersion: newVersion,
            timerCount: timers,
            target: target,
            searchAction: #selector(MenuTarget.search(_:)),
            runAction: #selector(MenuTarget.run(_:)),
            updateAction: #selector(MenuTarget.update(_:)),
            timersAction: #selector(MenuTarget.timers(_:))
        )
    }

    update([], searchHotKey: searchHotKey, timers: 2)
    check(
        menu.items.first?.title == "Timer attivi: 2" && menu.items.first?.action == #selector(MenuTarget.timers(_:)) && menu.items[1].isSeparatorItem,
        "the running timers are at the top of the menu"
    )

    update([], searchHotKey: searchHotKey)
    check(menu.items.map(\.title) == baseTitles, "without shortcuts the menu keeps only its usual items")

    let music = ShortcutDefinition(
        name: "Musica",
        action: .openApplication(path: "/Applications/Music.app"),
        hotKey: ShortcutHotKey(keyCode: 46, modifiers: [.command, .option], keyLabel: "M")
    )
    let browser = ShortcutDefinition(
        name: "Browser",
        action: .openDefaultBrowser,
        hotKey: ShortcutHotKey(keyCode: 122, modifiers: .control, keyLabel: "\u{F704}")
    )
    update([music, browser], searchHotKey: searchHotKey)
    check(
        menu.items.map(\.title) == ["Musica", "Browser", "", "Cerca shortcut…"] + baseTitles
            && menu.items[2].isSeparatorItem,
        "the shortcuts come first, followed by the quick search and the usual items"
    )
    check(
        menu.items[0].keyEquivalent == "m"
            && menu.items[0].keyEquivalentModifierMask == [.command, .option],
        "a shortcut shows its hotkey"
    )
    check(
        menu.items[1].keyEquivalent == String(UnicodeScalar(NSF1FunctionKey)!)
            && menu.items[1].keyEquivalentModifierMask == .control,
        "a function key is shown as such"
    )
    check(
        menu.items[3].keyEquivalent == " "
            && menu.items[3].keyEquivalentModifierMask == [.command, .shift],
        "the quick search shows its hotkey"
    )
    check(menu.items[0].image != nil && menu.items[1].image != nil, "each shortcut has the icon of its action")

    menu.performActionForItem(at: 1)
    check(target.ran == [browser.id], "choosing a shortcut runs that shortcut")
    menu.performActionForItem(at: 3)
    check(target.searches == 1, "the quick search opens from the menu")

    var renamed = music
    renamed.name = String(repeating: "Lungo ", count: 20)
    update([renamed], searchHotKey: nil)
    check(
        menu.items.count == baseTitles.count + 3 && menu.items[0].title.count <= 41
            && menu.items[0].title.hasSuffix("…"),
        "updating replaces the old shortcuts and shortens very long names"
    )
    check(menu.items[2].keyEquivalent.isEmpty, "an unavailable quick search hotkey is not shown")
    update([], searchHotKey: nil)
    check(menu.items.map(\.title) == baseTitles, "deleting the last shortcut restores the usual menu")

    update([], searchHotKey: nil, newVersion: "0.2.0")
    check(
        menu.items.map(\.title) == ["Aggiorna alla versione 0.2.0…", ""] + baseTitles && menu.items[1].isSeparatorItem,
        "a new version comes first, even without shortcuts"
    )
    menu.performActionForItem(at: 0)
    check(target.updates == 1, "the new version can be opened from the menu")
    update([music], searchHotKey: nil, newVersion: "0.2.0")
    check(menu.items.map(\.title).prefix(3) == ["Aggiorna alla versione 0.2.0…", "", "Musica"], "the shortcuts follow the new version")
    update([], searchHotKey: nil)
    check(menu.items.map(\.title) == baseTitles, "after the update the menu is the usual one")
}

MainActor.assumeIsolated { runChecks() }
