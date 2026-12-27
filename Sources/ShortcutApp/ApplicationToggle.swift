import AppKit
import ShortcutCore

enum HotKeyHidePreference {
    static let key = "hotKeyHidesApp"

    static func value(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}

/// The browser macOS opens the links with.
@MainActor
func defaultBrowserURL() -> URL? {
    URL(string: "https://example.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
}

/// The hotkey that opens an app hides it when it is already in front.
@MainActor
struct ApplicationToggle {
    struct FrontApplication {
        let identifier: String?
        /// An app without windows, such as the Finder after closing them all, must open one instead.
        let hasWindows: () -> Bool
        let hide: () -> Void
    }

    var front: @MainActor () -> FrontApplication? = ApplicationToggle.frontApplication
    var browser: @MainActor () -> URL? = defaultBrowserURL

    /// False when there is nothing to hide, and the shortcut must run as usual.
    func hide(for action: ShortcutAction) -> Bool {
        let application: URL? = switch action {
        case .openApplication(let path): URL(fileURLWithPath: path)
        case .openDefaultBrowser: browser()
        case .openWebsite, .openItem, .openTogether, .searchWeb, .convertFile, .controlMusic, .runTerminalCommand: nil
        }
        // Compared by identifier: macOS keeps some apps, such as Safari, in another place than the one it shows.
        guard let application, let identifier = Bundle(url: application)?.bundleIdentifier,
              let front = front(), front.identifier == identifier, front.hasWindows() else { return false }
        front.hide()
        return true
    }

    static func frontApplication() -> FrontApplication? {
        guard let application = NSWorkspace.shared.frontmostApplication else { return nil }
        let process = application.processIdentifier
        return FrontApplication(
            identifier: application.bundleIdentifier,
            hasWindows: { hasWindows(process) },
            // Its answer is not used: macOS says that it failed also when the app disappears.
            hide: { _ = application.hide() }
        )
    }

    /// Reads only who owns the windows on the screen, which needs no permission.
    private nonisolated static func hasWindows(_ process: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] ?? []
        return windows.contains { window in
            window[kCGWindowOwnerPID as String] as? pid_t == process
                // Menus and panels float on other levels.
                && window[kCGWindowLayer as String] as? Int == 0
                && (window[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
    }
}
