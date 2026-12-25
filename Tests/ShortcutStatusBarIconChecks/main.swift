import AppKit

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
@main
enum ShortcutStatusBarIconChecks {
    static func main() {
        let image = ShortcutStatusBarIcon.makeTemplateImage()
        check(image.isTemplate, "status-bar icon is template-rendered")
        check(
            image.size == NSSize(width: 18, height: 18),
            "status-bar icon uses the native 18-point size"
        )
        check(
            image.accessibilityDescription == "Shortcut Launcher",
            "status-bar icon keeps its accessible name"
        )
    }
}
