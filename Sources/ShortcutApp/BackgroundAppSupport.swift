import AppKit
import ShortcutCore

enum DockIconPreference {
    static let key = "showAppInDock"

    static func value(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    static func activationPolicy(showInDock: Bool) -> NSApplication.ActivationPolicy {
        showInDock ? .regular : .accessory
    }
}

enum ConversionMenuPreference {
    static let key = "keepConversionMenuOpen"

    static func value(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}

/// How large the user wants the floating capsules.
enum CapsuleSizePreference {
    /// Named after the Terminal, the first capsule with a size: another name would lose the user's choice.
    static let key = "terminalCapsuleScale"
    static let range = 0.8...2.0

    static func value(from defaults: UserDefaults) -> Double {
        let scale = defaults.object(forKey: key) as? Double ?? 1
        return min(max(scale, range.lowerBound), range.upperBound)
    }
}

@MainActor
func makeBackgroundMenu(
    target: AnyObject,
    openMainAction: Selector,
    settingsAction: Selector
) -> NSMenu {
    let menu = NSMenu()
    let openItem = NSMenuItem(
        title: tr("Apri Shortcut Launcher"),
        action: openMainAction,
        keyEquivalent: ""
    )
    openItem.target = target
    menu.addItem(openItem)

    let settingsItem = NSMenuItem(
        title: tr("Impostazioni…"),
        action: settingsAction,
        keyEquivalent: ""
    )
    settingsItem.target = target
    menu.addItem(settingsItem)
    menu.addItem(.separator())

    let quitItem = NSMenuItem(
        title: tr("Esci"),
        action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: ""
    )
    quitItem.target = NSApplication.shared
    menu.addItem(quitItem)
    return menu
}
