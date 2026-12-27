import AppKit
import ShortcutCore

/// Looks for a new version, tells the user, and installs it when asked.
@MainActor
final class AppUpdater: ObservableObject {
    enum Activity { case none, checking, installing }

    typealias Load = @Sendable (URL) async throws -> Data

    private static let lastCheckKey = "updateLastCheck"
    private static let answerKey = "updateAnswer"
    private static let announcedKey = "updateAnnounced"

    let version: AppVersion
    @Published private(set) var release: AppRelease?
    @Published private(set) var activity = Activity.none
    @Published private(set) var problem: UpdateError?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var frequency: UpdateFrequency

    private let application: URL
    private let identifier: String
    private let source: UpdateSource
    private let defaults: UserDefaults
    private let load: Load
    private let notify: (AppVersion) -> Void
    private let relaunch: (URL) -> Void
    private var timer: Timer?

    init(
        version: AppVersion,
        application: URL,
        identifier: String,
        source: UpdateSource,
        defaults: UserDefaults,
        load: @escaping Load,
        notify: @escaping (AppVersion) -> Void,
        relaunch: @escaping (URL) -> Void
    ) {
        self.version = version
        self.application = application
        self.identifier = identifier
        self.source = source
        self.defaults = defaults
        self.load = load
        self.notify = notify
        self.relaunch = relaunch
        lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
        frequency = UpdateFrequency.value(from: defaults)
        // A version found before the app was closed is still waiting to be installed.
        release = defaults.data(forKey: Self.answerKey)
            .flatMap { try? AppRelease(gitHub: $0, repository: source.repository) }
            .flatMap { try? Self.update($0, from: version) }
    }

    /// The updater of the running app.
    convenience init(notify: @escaping (AppVersion) -> Void) {
        let app = Bundle.main
        self.init(
            version: (app.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
                ?? AppVersion("0")!,
            application: app.bundleURL,
            identifier: app.bundleIdentifier ?? "",
            source: .gitHub,
            defaults: .standard,
            load: Self.download,
            notify: notify,
            relaunch: Self.reopen
        )
    }

    /// The release, when it is newer than the app. One that is not signed is not even offered.
    private static func update(_ latest: AppRelease, from version: AppVersion) throws -> AppRelease? {
        guard latest.version > version else { return nil }
        guard latest.signature != nil else { throw UpdateError.notGenuine }
        return latest
    }

    /// Checks shortly after the launch, then whenever the chosen time has passed.
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 3_600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkIfDue(now: Date()) }
        }
        timer.tolerance = 600
        timer.fireDate = Date(timeIntervalSinceNow: 5)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func setFrequency(_ frequency: UpdateFrequency) {
        self.frequency = frequency
        defaults.set(frequency.rawValue, forKey: UpdateFrequency.key)
        Task { await checkIfDue(now: Date()) }
    }

    func checkIfDue(now: Date) async {
        guard frequency.isDue(lastCheck: lastCheck, now: now) else { return }
        await check(isAutomatic: true)
    }

    func check(isAutomatic: Bool = false) async {
        guard activity == .none else { return }
        activity = .checking
        defer { activity = .none }
        do {
            guard let answer = try? await load(source.feed) else { throw UpdateError.unreachable }
            let latest = try AppRelease(gitHub: answer, repository: source.repository)
            release = nil
            release = try Self.update(latest, from: version)
            problem = nil
            let now = Date()
            lastCheck = now
            defaults.set(now, forKey: Self.lastCheckKey)
            defaults.set(answer, forKey: Self.answerKey)
        } catch {
            // Nobody asked for an automatic check, so it fails quietly and is repeated later.
            if !isAutomatic { problem = error as? UpdateError }
            return
        }
        guard isAutomatic, let release, defaults.string(forKey: Self.announcedKey) != release.version.description else {
            return
        }
        defaults.set(release.version.description, forKey: Self.announcedKey)
        notify(release.version)
    }

    func install() async {
        guard activity == .none, let release else { return }
        activity = .installing
        problem = nil
        do {
            guard let address = release.signature else { throw UpdateError.notGenuine }
            guard let archive = try? await load(release.download), let signature = try? await load(address) else {
                throw UpdateError.cannotDownload
            }
            let application = application, key = source.key
            let newIdentifier = try await Task.detached(priority: .userInitiated) {
                try UpdateInstaller.install(archive, signature: signature, key: key, of: release, over: application)
            }.value
            UpdateInstaller.carrySettings(from: identifier, to: newIdentifier)
            relaunch(application)
        } catch {
            problem = error as? UpdateError ?? .cannotReplace
            activity = .none
        }
    }

    /// Asks GitHub without cookies and without saying anything about this Mac.
    private static let download: Load = { url in
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("ShortcutLauncher", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Closes the app and opens it again from the same place, once it has really closed.
    private static func reopen(_ application: URL) {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = [
            "-c", #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open "$2""#,
            "sh", String(ProcessInfo.processInfo.processIdentifier), application.path
        ]
        guard (try? helper.run()) != nil else { return }
        NSApplication.shared.terminate(nil)
    }
}
