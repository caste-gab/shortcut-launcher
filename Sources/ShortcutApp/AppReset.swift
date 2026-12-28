import Foundation

/// Takes the app back to when it was installed.
struct AppReset {
    /// The folder of the app, with the shortcuts and the notes. A folder that the user has chosen for the notes is not here,
    /// and is not touched.
    let support: URL
    var defaults = UserDefaults.standard
    /// What macOS knows the app by.
    var domain = Bundle.main.bundleIdentifier ?? ""
    var library = URL.libraryDirectory
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// They go to the Trash, where they can be taken back. If they cannot, nothing has changed.
    func removeFiles() throws {
        if FileManager.default.fileExists(atPath: support.path) { try trash(support) }
    }

    /// The last thing before the app quits: until then its windows can write their settings again.
    func removeSettings() {
        guard !domain.isEmpty else { return }
        defaults.removePersistentDomain(forName: domain)
        for folder in ["Caches", "HTTPStorages", "WebKit"] {
            try? FileManager.default.removeItem(at: library.appendingPathComponent(folder).appendingPathComponent(domain))
        }
    }
}
