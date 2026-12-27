import AppKit
import CryptoKit
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        print("FAIL: \(message)")
        exit(1)
    }
    print("PASS: \(message)")
}

func shell(_ path: String, _ arguments: String...) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardError = FileHandle.nullDevice
    try! process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { fatalError("\(path) \(arguments)") }
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("update-checks-\(UUID().uuidString)")
let repository = URL(string: "https://github.com/someone/launcher")!
/// The key of who publishes the app, and the one of somebody who got into the account.
let ownKey = Curve25519.Signing.PrivateKey(), otherKey = Curve25519.Signing.PrivateKey()
let source = UpdateSource(
    feed: URL(string: "https://api.example.com/latest")!, repository: repository, key: ownKey.publicKey
)

/// What is in the file beside the zip.
func signature(_ data: Data, by key: Curve25519.Signing.PrivateKey = ownKey) -> Data {
    Data((try! key.signature(for: data).base64EncodedString() + "\n").utf8)
}

/// A small signed app that prints its version.
func makeApp(
    at url: URL, version: String, tool: String = "tool", identifier: String = "test.launcher", minimumSystem: String = "14.0"
) {
    let contents = url.appendingPathComponent("Contents")
    let executable = contents.appendingPathComponent("MacOS/Launcher")
    try! FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! FileManager.default.copyItem(at: work.appendingPathComponent(tool), to: executable)
    let info: [String: Any] = [
        "CFBundleExecutable": "Launcher", "CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version, "LSMinimumSystemVersion": minimumSystem
    ]
    try! PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    shell("/usr/bin/codesign", "--force", "--sign", "-", url.path)
}

func version(of app: URL) -> String? {
    NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
}

func zip(_ app: URL) -> Data {
    let file = work.appendingPathComponent("\(UUID().uuidString).zip")
    shell("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, file.path)
    return try! Data(contentsOf: file)
}

func digest(_ data: Data) -> String {
    "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func feed(
    tag: String,
    digest: String? = "sha256:" + String(repeating: "a", count: 64),
    download: String = "https://github.com/someone/launcher/releases/download/v1/App.zip",
    name: String = "App.zip",
    signature: String? = "https://github.com/someone/launcher/releases/download/v1/App.zip.sig",
    draft: Bool = false
) -> Data {
    var asset: [String: Any] = ["name": name, "browser_download_url": download]
    asset["digest"] = digest
    let signed = signature.map { [["name": name + ".sig", "browser_download_url": $0]] } ?? []
    return try! JSONSerialization.data(withJSONObject: [
        "tag_name": tag, "html_url": "https://github.com/someone/launcher/releases/tag/\(tag)",
        "draft": draft, "prerelease": false, "assets": signed + [asset]
    ])
}

func error(_ work: () throws -> Void) -> UpdateError? {
    do { try work() } catch { return error as? UpdateError }
    return nil
}

/// What the updater asked for, and the answers it gets.
final class FakeNetwork: @unchecked Sendable {
    var answers: [URL: Data] = [:]
    var requests: [URL] = []
    func load(_ url: URL) async throws -> Data {
        requests.append(url)
        guard let data = answers[url] else { throw URLError(.notConnectedToInternet) }
        return data
    }
}

@MainActor
func runChecks() async {
    try! FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: work) }
    let code = work.appendingPathComponent("tool.c")
    try! Data("int main(void) { return 0; }".utf8).write(to: code)
    shell("/usr/bin/clang", code.path, "-o", work.appendingPathComponent("tool").path)
    #if arch(arm64)
    let otherProcessor = "x86_64"
    #else
    let otherProcessor = "arm64"
    #endif
    shell("/usr/bin/clang", "-arch", otherProcessor, code.path, "-o", work.appendingPathComponent("other-tool").path)

    // Versions
    let ordered = ["0.1.1", "0.2", "0.10.0", "1.0"].compactMap(AppVersion.init)
    check(ordered.count == 4 && ordered == ordered.sorted(), "0.10 comes after 0.2, and 1.0 after both")
    check(AppVersion("v0.2.0") == AppVersion("0.2"), "The tag v0.2.0 is the version 0.2")
    check(AppVersion("v0.2.0")?.description == "0.2.0", "A version is shown without the v of its tag")
    check(["", "v", "1.x", "1..2", "-1.0", "latest"].allSatisfy { AppVersion($0) == nil }, "Anything else is not a version")

    // How often
    let calendar = Calendar(identifier: .gregorian)
    let day = calendar.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 10))!
    func after(_ days: Double) -> Date { day.addingTimeInterval(days * 86_400) }
    func due(_ frequency: UpdateFrequency, _ days: Double) -> Bool {
        frequency.isDue(lastCheck: day, now: after(days), calendar: calendar)
    }
    check(!due(.daily, 0.9) && due(.daily, 1), "Every day: the next check comes after one day")
    check(!due(.weekly, 6.9) && due(.weekly, 7), "Every week: the next check comes after seven days")
    check(!due(.monthly, 27.9) && due(.monthly, 28), "Every month: from 31 January the next check is on 28 February")
    check(!due(.never, 9_999), "Never: no automatic check")
    check(UpdateFrequency.weekly.isDue(lastCheck: nil, now: day, calendar: calendar), "The first check happens at once")
    check(due(.monthly, -3), "A clock moved back does not stop the checks")
    let suite = "update-checks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(UpdateFrequency.value(from: defaults) == .weekly, "Without a choice the app checks every week")

    // What GitHub answers
    let release = try! AppRelease(gitHub: feed(tag: "v0.2.0"), repository: repository)
    check(release.version == AppVersion("0.2.0") && release.digest == String(repeating: "a", count: 64), "Read version and fingerprint")
    check(release.signature?.lastPathComponent == "App.zip.sig", "Find the signature beside the zip")
    for (address, reason) in [(nil, "is missing"), ("https://example.com/App.zip.sig", "is on another site")] {
        let release = try! AppRelease(gitHub: feed(tag: "v0.2.0", signature: address), repository: repository)
        check(release.signature == nil, "A release has no signature when it \(reason)")
    }
    for (data, reason) in [
        (feed(tag: "latest"), "the tag is not a version"),
        (feed(tag: "v1.0", digest: nil), "the fingerprint is missing"),
        (feed(tag: "v1.0", digest: "md5:abc"), "the fingerprint is not SHA-256"),
        (feed(tag: "v1.0", name: "notes.txt"), "there is no zip file"),
        (feed(tag: "v1.0", draft: true), "it is a draft"),
        (feed(tag: "v1.0", download: "https://example.com/App.zip"), "the file is on another site"),
        (feed(tag: "v1.0", download: "https://github.com/another/launcher/releases/download/v1/App.zip"), "the file is in another repository"),
        (feed(tag: "v1.0", download: "http://github.com/someone/launcher/releases/download/v1/App.zip"), "the connection is not protected"),
        (Data("<html>".utf8), "it is not a release")
    ] {
        check(error { _ = try AppRelease(gitHub: data, repository: repository) } == .noDownload, "Refuse a release when \(reason)")
    }

    // Installing
    let installed = work.appendingPathComponent("Folder/My Launcher.app")
    makeApp(at: installed, version: "0.1.0")
    func package(
        _ name: String, version: String = "0.2.0", tool: String = "tool", minimumSystem: String = "14.0",
        change: (URL) -> Void = { _ in }
    ) -> Data {
        let app = work.appendingPathComponent("\(name)/New Name.app")
        makeApp(at: app, version: version, tool: tool, minimumSystem: minimumSystem)
        change(app)
        return zip(app)
    }
    func install(_ data: Data, digest expected: String? = nil, signature signed: Data? = nil, over app: URL? = nil) throws {
        let release = try AppRelease(gitHub: feed(tag: "v0.2.0", digest: expected ?? digest(data)), repository: repository)
        try UpdateInstaller.install(data, signature: signed ?? signature(data), key: ownKey.publicKey, of: release, over: app ?? installed)
    }
    let good = package("good")
    for (data, expected, reason, wanted) in [
        (good, "sha256:" + String(repeating: "b", count: 64), "its fingerprint is different", UpdateError.damaged),
        (Data("not a zip".utf8), nil, "it is not an archive", .damaged),
        (package("other", version: "0.3.0"), nil, "it contains another version", .damaged),
        (package("changed") { try! Data("x".utf8).write(to: $0.appendingPathComponent("Contents/extra")) }, nil, "it was changed after signing", .damaged),
        (package("future", minimumSystem: "99.0"), nil, "it needs a later macOS", .notForThisMac),
        (package("processor", tool: "other-tool"), nil, "it is for another processor", .notForThisMac)
    ] as [(Data, String?, String, UpdateError)] {
        check(error { try install(data, digest: expected) } == wanted && version(of: installed) == "0.1.0", "Keep the current app when \(reason)")
    }
    for (signed, reason) in [
        (signature(good, by: otherKey), "somebody else signed it"),
        (signature(package("signed", version: "0.1.9")), "the signature is of another file"),
        (Data(), "the signature is empty"),
        (Data("not a signature".utf8), "the signature cannot be read")
    ] {
        check(error { try install(good, signature: signed) } == .notGenuine && version(of: installed) == "0.1.0", "Keep the current app when \(reason)")
    }
    let locked = work.appendingPathComponent("Locked/Launcher.app")
    makeApp(at: locked, version: "0.1.0")
    try! FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.deletingLastPathComponent().path)
    check(error { try install(good, over: locked) } == .cannotReplace && version(of: locked) == "0.1.0", "Say when the folder of the app cannot be changed")
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.deletingLastPathComponent().path)
    check(error { try install(good, over: URL(fileURLWithPath: "/AppTranslocation/y/d/Launcher.app")) } == .cannotReplace, "Say when macOS runs the app from a temporary place")
    check(error { try install(good) } == nil && version(of: installed) == "0.2.0", "Replace the app and keep its name and place")
    shell("/usr/bin/codesign", "--verify", "--strict", installed.path)
    check(true, "The new app keeps a valid signature")
    check((try! FileManager.default.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path)) == ["My Launcher.app"], "Leave nothing else beside the app")

    // Settings follow the app when the published one has another identifier
    let old = suite + ".old", new = suite + ".new"
    defer { [old, new].forEach { defaults.removePersistentDomain(forName: $0) } }
    defaults.setPersistentDomain(["searchEngine": "ecosia"], forName: old)
    UpdateInstaller.carrySettings(from: old, to: new)
    check(defaults.persistentDomain(forName: new)?["searchEngine"] as? String == "ecosia", "Carry the settings to the new identifier")
    defaults.setPersistentDomain(["searchEngine": "bing"], forName: old)
    UpdateInstaller.carrySettings(from: old, to: new)
    check(defaults.persistentDomain(forName: new)?["searchEngine"] as? String == "ecosia", "Never replace settings that are already there")

    // The updater
    let network = FakeNetwork()
    var notified: [String] = []
    var relaunched: [URL] = []
    func updater() -> AppUpdater {
        AppUpdater(
            version: AppVersion("0.1.0")!, application: installed, identifier: "test.launcher", source: source,
            defaults: defaults, load: network.load,
            notify: { notified.append($0.description) }, relaunch: { relaunched.append($0) }
        )
    }
    var app = updater()
    await app.check()
    check(app.problem == .unreachable && app.lastCheck == nil && app.release == nil, "Without a connection say so, and check again later")
    network.answers[source.feed] = feed(tag: "v0.1.0")
    await app.check()
    check(app.release == nil && app.problem == nil && app.lastCheck != nil, "The same version is not an update")
    network.requests = []
    await app.checkIfDue(now: Date())
    check(network.requests.isEmpty, "No automatic check before its time")
    network.answers[source.feed] = feed(tag: "v0.1.0", signature: nil)
    await app.check()
    check(app.problem == nil, "The version already here does not need a signature")
    network.answers[source.feed] = feed(tag: "v0.2.0", digest: digest(good), signature: nil)
    await app.checkIfDue(now: Date().addingTimeInterval(8 * 86_400))
    check(app.release == nil && notified.isEmpty && app.problem == nil, "A new version without a signature is not announced")
    await app.check()
    check(app.release == nil && app.problem == .notGenuine, "Whoever asks is told that it is not signed")
    app = updater()
    check(app.release == nil, "A version without a signature is not offered when the app opens again")
    network.answers[source.feed] = feed(tag: "v0.2.0", digest: digest(good))
    await app.checkIfDue(now: Date().addingTimeInterval(8 * 86_400))
    check(app.release?.version == AppVersion("0.2.0") && notified == ["0.2.0"], "The weekly check finds the new version and sends a notification")
    app = updater()
    check(app.lastCheck != nil && app.release?.version == AppVersion("0.2.0"), "The new version found is remembered when the app opens again")
    await app.checkIfDue(now: Date().addingTimeInterval(16 * 86_400))
    check(app.release != nil && notified == ["0.2.0"], "The same version is announced once")
    app.setFrequency(.never)
    network.requests = []
    await app.checkIfDue(now: Date().addingTimeInterval(400 * 86_400))
    check(network.requests.isEmpty && UpdateFrequency.value(from: defaults) == .never, "Never means never")
    app.setFrequency(.daily)
    check(UpdateFrequency.value(from: defaults) == .daily && app.frequency == .daily, "The choice is saved")
    network.answers[source.feed] = feed(tag: "v0.3.0", digest: digest(good))
    await app.check()
    check(app.release?.version == AppVersion("0.3.0") && notified == ["0.2.0"], "A check asked by the user does not send a notification")

    try! FileManager.default.removeItem(at: installed)
    makeApp(at: installed, version: "0.1.0")
    await app.install()
    check(app.problem == .cannotDownload && relaunched.isEmpty && app.release != nil, "A failed download can be tried again")
    network.answers[source.feed] = feed(tag: "v0.2.0", digest: digest(good))
    await app.check()
    network.answers[app.release!.signature!] = signature(good)
    network.answers[app.release!.download] = Data("changed".utf8)
    await app.install()
    check(app.problem == .damaged && relaunched.isEmpty && version(of: installed) == "0.1.0", "A changed file is not installed")
    network.answers[app.release!.download] = good
    network.answers[app.release!.signature!] = signature(good, by: otherKey)
    await app.install()
    check(app.problem == .notGenuine && relaunched.isEmpty && version(of: installed) == "0.1.0", "A file signed by somebody else is not installed, even with the right fingerprint")
    network.answers[app.release!.signature!] = nil
    await app.install()
    check(app.problem == .cannotDownload && version(of: installed) == "0.1.0", "Without its signature a file is not installed")
    network.answers[app.release!.signature!] = signature(good)
    await app.install()
    check(app.problem == nil && relaunched == [installed] && version(of: installed) == "0.2.0", "Install the update and open the app again")
    check(app.activity == .installing, "The button stays off until the app closes")
}

Task { @MainActor in
    await runChecks()
    exit(0)
}
RunLoop.main.run()
