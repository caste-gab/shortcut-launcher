import AppKit
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

/// Pretends that an app is in front, without touching the real ones.
@MainActor
func hides(_ action: ShortcutAction, front: String?, windows: Bool = true, browser: String = "/System/Applications/Notes.app") -> Bool {
    var hidden = 0
    let toggle = ApplicationToggle(
        front: { front.map { name in .init(identifier: name, hasWindows: { windows }, hide: { hidden += 1 }) } },
        browser: { URL(fileURLWithPath: browser) }
    )
    let result = toggle.hide(for: action)
    check(result == (hidden == 1), "the answer says whether the app was hidden")
    return result
}

MainActor.assumeIsolated {
    let mail = ShortcutAction.openApplication(path: "/System/Applications/Mail.app")
    check(hides(mail, front: "com.apple.mail"), "the hotkey of the app in front hides it")
    check(!hides(mail, front: "com.apple.Notes") && !hides(mail, front: nil), "behind another app it opens as usual")
    check(!hides(mail, front: "com.apple.mail", windows: false), "without windows the app opens one instead of hiding")
    check(!hides(.openApplication(path: "/Applications/Assente.app"), front: "com.apple.mail"), "a missing app is left to the ordinary error")
    check(hides(.openDefaultBrowser, front: "com.apple.Notes") && !hides(.openDefaultBrowser, front: "com.apple.mail"), "the browser works in the same way")
    check(
        ![.openWebsite(url: "https://example.com"), .openItem(path: "/tmp"), .openTogether([mail]), .searchWeb, .convertFile, .controlMusic, .runTerminalCommand(command: "")]
            .contains { hides($0, front: "com.apple.mail") },
        "the other actions never hide anything"
    )

    let suite = "ApplicationToggle-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(HotKeyHidePreference.value(from: defaults), "at first the hotkey also hides")
    defaults.set(false, forKey: HotKeyHidePreference.key)
    check(!HotKeyHidePreference.value(from: defaults), "it can be turned off")
}
