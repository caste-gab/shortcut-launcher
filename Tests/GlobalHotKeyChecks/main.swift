import AppKit
import Carbon
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

/// Delivers the event macOS sends when a registered hotkey is pressed.
func pressHotKey(id: UInt32) {
    var event: EventRef?
    CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
    var hotKeyID = EventHotKeyID(signature: 0x5348544B, id: id)
    SetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        MemoryLayout<EventHotKeyID>.size, &hotKeyID
    )
    SendEventToEventTarget(event, GetApplicationEventTarget())
    ReleaseEvent(event)
}

// Combinations nobody uses, registered only while this check runs.
let everyModifier: ShortcutModifiers = [.command, .option, .control, .shift]
let first = ShortcutHotKey(keyCode: 80, modifiers: everyModifier)
let second = ShortcutHotKey(keyCode: 90, modifiers: everyModifier)
let shortcut = ShortcutDefinition(name: "Prova", action: .convertFile, hotKey: first)

_ = NSApplication.shared
let manager = GlobalHotKeyManager()
var triggered: [UUID] = []
var searches = 0
manager.onTrigger = { triggered.append($0) }
manager.onQuickSearch = { searches += 1 }

check(manager.register([shortcut]).isEmpty, "a shortcut hotkey is registered")
check(manager.registerQuickSearch(second), "the quick search hotkey is registered beside it")
pressHotKey(id: 1)
check(triggered == [shortcut.id] && searches == 0, "the shortcut hotkey runs only the shortcut")
pressHotKey(id: GlobalHotKeyManager.quickSearchID)
check(triggered.count == 1 && searches == 1, "the quick search hotkey opens only the quick search")

check(!manager.registerQuickSearch(first), "a hotkey used by a shortcut is refused to the quick search")
check(manager.registerQuickSearch(first) == false && manager.register([shortcut]).isEmpty, "shortcuts keep their hotkey")
check(manager.registerQuickSearch(second), "the quick search can move to a free hotkey")
let moved = ShortcutDefinition(id: shortcut.id, name: "Prova", action: .convertFile, hotKey: second)
check(manager.register([moved]).isEmpty, "a shortcut wins over the quick search when both want a hotkey")
check(!manager.registerQuickSearch(second), "the quick search then reports that its hotkey is taken")
_ = manager.unregister(shortcutID: shortcut.id)
check(manager.registerQuickSearch(second), "deleting the shortcut frees its hotkey for the quick search")
