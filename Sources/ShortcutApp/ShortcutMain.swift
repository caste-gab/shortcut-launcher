import AppKit

@main
@MainActor
enum ShortcutMain {
    private static var appDelegate: ShortcutAppDelegate?

    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(
            DockIconPreference.activationPolicy(
                showInDock: DockIconPreference.value(from: .standard)
            )
        )
        let delegate = ShortcutAppDelegate()
        appDelegate = delegate
        application.delegate = delegate
        application.run()
    }
}
