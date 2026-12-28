import AppKit
import ShortcutCore
import UserNotifications

/// Tells the user about a new version, even while the app has no window open.
@MainActor
final class UpdateNotifications: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    /// The user refused the notifications in macOS.
    @Published private(set) var areRefused = false
    var onOpen: (() -> Void)?

    // macOS closes a program that asks for this outside an app, such as with swift run.
    private let center = Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil

    func start() {
        center?.delegate = self
        refresh()
    }

    func refresh() {
        guard let center else { return }
        Task { areRefused = await center.notificationSettings().authorizationStatus == .denied }
    }

    /// macOS asks the user only the first time.
    func requestPermission() {
        guard let center else { return }
        Task {
            _ = try? await center.requestAuthorization(options: [.alert])
            refresh()
        }
    }

    func announce(_ version: AppVersion) {
        guard let center else { return }
        Task {
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return refresh() }
            let content = UNMutableNotificationContent()
            content.title = tr("È disponibile la versione \(version.description)")
            content.body = tr("Fai clic per aggiornare Shortcut Launcher.")
            try? await center.add(UNNotificationRequest(identifier: "update", content: content, trigger: nil))
        }
    }

    /// Those still in Notification Center would open an app that knows nothing of them.
    func forget() {
        center?.removeAllDeliveredNotifications()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        await MainActor.run { onOpen?() }
    }
}
