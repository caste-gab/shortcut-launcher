import AppKit
import ShortcutCore

private let shortcutSectionTag = 1
private let longestMenuTitle = 40

/// Puts a new version, the timers, the shortcuts, and the quick search above the usual items of the menu bar menu.
/// Called every time the menu opens, so it always shows the current shortcuts.
@MainActor
func updateBackgroundMenu(
    _ menu: NSMenu,
    shortcuts: [ShortcutDefinition],
    searchHotKey: ShortcutHotKey?,
    newVersion: String?,
    timerCount: Int,
    target: AnyObject,
    searchAction: Selector,
    runAction: Selector,
    updateAction: Selector,
    timersAction: Selector
) {
    for item in menu.items where item.tag == shortcutSectionTag {
        menu.removeItem(item)
    }

    var section: [NSMenuItem] = []
    if let newVersion {
        section.append(NSMenuItem(
            title: tr("Aggiorna alla versione \(newVersion)…"), action: updateAction, keyEquivalent: ""
        ))
        section.append(.separator())
    }
    if timerCount > 0 {
        section.append(NSMenuItem(title: tr("Timer attivi: \(timerCount)"), action: timersAction, keyEquivalent: ""))
        section.append(.separator())
    }
    section += shortcuts.map { shortcut in
        let item = NSMenuItem(title: menuTitle(shortcut.name), action: runAction, keyEquivalent: "")
        item.representedObject = shortcut.id
        item.image = NSImage(
            systemSymbolName: ShortcutActionChoice(shortcut.action).systemImage,
            accessibilityDescription: nil
        )
        item.show(shortcut.hotKey)
        return item
    }
    if !shortcuts.isEmpty {
        section.append(.separator())
        let searchItem = NSMenuItem(title: tr("Cerca shortcut…"), action: searchAction, keyEquivalent: "")
        if let searchHotKey { searchItem.show(searchHotKey) }
        section.append(searchItem)
    }

    for (index, item) in section.enumerated() {
        item.tag = shortcutSectionTag
        if !item.isSeparatorItem { item.target = target }
        menu.insertItem(item, at: index)
    }
}

private func menuTitle(_ name: String) -> String {
    guard name.count > longestMenuTitle else { return name }
    return name.prefix(longestMenuTitle).trimmingCharacters(in: .whitespaces) + "…"
}

private extension NSMenuItem {
    func show(_ hotKey: ShortcutHotKey) {
        guard let key = hotKey.menuKeyEquivalent else { return }
        keyEquivalent = key
        var mask: NSEvent.ModifierFlags = []
        if hotKey.modifiers.contains(.command) { mask.insert(.command) }
        if hotKey.modifiers.contains(.option) { mask.insert(.option) }
        if hotKey.modifiers.contains(.control) { mask.insert(.control) }
        if hotKey.modifiers.contains(.shift) { mask.insert(.shift) }
        keyEquivalentModifierMask = mask
    }
}

private extension ShortcutHotKey {
    /// The character AppKit uses to draw the key in a menu, or nil when the key has no known character.
    var menuKeyEquivalent: String? {
        if let special = Self.specialMenuKeys[keyCode] {
            return UnicodeScalar(special).map(String.init)
        }
        return keyLabel.count == 1 ? keyLabel.lowercased() : nil
    }

    private static let specialMenuKeys: [UInt16: Int] = [
        36: 0x0D, 76: 0x03, 48: 0x09, 49: 0x20, 51: 0x08, 117: 0x7F, 53: 0x1B,
        123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey,
        125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey,
        115: NSHomeFunctionKey, 119: NSEndFunctionKey,
        116: NSPageUpFunctionKey, 121: NSPageDownFunctionKey,
        122: NSF1FunctionKey, 120: NSF2FunctionKey, 99: NSF3FunctionKey, 118: NSF4FunctionKey,
        96: NSF5FunctionKey, 97: NSF6FunctionKey, 98: NSF7FunctionKey, 100: NSF8FunctionKey,
        101: NSF9FunctionKey, 109: NSF10FunctionKey, 103: NSF11FunctionKey, 111: NSF12FunctionKey,
        105: NSF13FunctionKey, 107: NSF14FunctionKey, 113: NSF15FunctionKey, 106: NSF16FunctionKey,
        64: NSF17FunctionKey, 79: NSF18FunctionKey, 80: NSF19FunctionKey, 90: NSF20FunctionKey
    ]
}
