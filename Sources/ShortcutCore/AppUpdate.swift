import CryptoKit
import Foundation
import Security

/// A version such as 0.2.0. The tags of the releases put a v in front of it.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let description: String
    private let numbers: [Int]

    public init?(_ text: String) {
        let text = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard numbers.count == parts.count else { return nil }
        description = text
        self.numbers = Array(numbers.reversed().drop { $0 == 0 }.reversed())
    }

    public static func == (left: AppVersion, right: AppVersion) -> Bool {
        left.numbers == right.numbers
    }

    public static func < (left: AppVersion, right: AppVersion) -> Bool {
        left.numbers.lexicographicallyPrecedes(right.numbers)
    }
}

/// How often the app looks for a new version by itself.
public enum UpdateFrequency: String, CaseIterable, Sendable {
    case daily, weekly, monthly, never

    public static let key = "updateFrequency"

    public static func value(from defaults: UserDefaults) -> UpdateFrequency {
        defaults.string(forKey: key).flatMap(UpdateFrequency.init) ?? .weekly
    }

    public var title: String {
        switch self {
        case .daily: tr("Ogni giorno")
        case .weekly: tr("Ogni settimana")
        case .monthly: tr("Ogni mese")
        case .never: tr("Mai")
        }
    }

    public func isDue(lastCheck: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        let interval: (Calendar.Component, Int)
        switch self {
        case .daily: interval = (.day, 1)
        case .weekly: interval = (.day, 7)
        case .monthly: interval = (.month, 1)
        case .never: return false
        }
        // A date in the future means that the clock was moved back.
        guard let lastCheck, lastCheck <= now,
              let next = calendar.date(byAdding: interval.0, value: interval.1, to: lastCheck) else { return true }
        return now >= next
    }
}

public enum UpdateError: LocalizedError, Sendable {
    case unreachable, noDownload, cannotDownload, damaged, notGenuine, notForThisMac, cannotReplace

    public var errorDescription: String? {
        switch self {
        case .unreachable: tr("Non riesco a controllare gli aggiornamenti. Verifica la connessione e riprova.")
        case .noDownload: tr("L’ultima versione pubblicata non ha un file da installare.")
        case .cannotDownload: tr("Non riesco a scaricare l’aggiornamento. Verifica la connessione e riprova.")
        case .damaged: tr("Il file scaricato non è quello pubblicato, quindi non l’ho installato.")
        case .notGenuine: tr("La nuova versione non ha la firma di chi fa l’app, quindi non l’ho installata.")
        case .notForThisMac: tr("La nuova versione non funziona su questo Mac.")
        case .cannotReplace: tr("Non posso sostituire l’app in questa cartella. Spostala in Applicazioni, riaprila e riprova.")
        }
    }
}

/// Where the new versions come from.
public struct UpdateSource: Sendable {
    public let feed: URL
    public let repository: URL
    /// Checks the signature of the files. Its private half is not on GitHub: whoever got into the account
    /// could publish a file, but not one that the app installs. See `scripts/update-key.swift`.
    public let key: Curve25519.Signing.PublicKey

    public init(feed: URL, repository: URL, key: Curve25519.Signing.PublicKey) {
        self.feed = feed
        self.repository = repository
        self.key = key
    }

    public static let gitHub = UpdateSource(
        feed: URL(string: "https://api.github.com/repos/caste-gab/shortcut-launcher/releases/latest")!,
        repository: URL(string: "https://github.com/caste-gab/shortcut-launcher")!,
        key: try! Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "YdPLku3RToArN/7xZcoyI5zFhJpFO2kq9XKxsuEw6Gw=")!)
    )
}

/// A published version of the app.
public struct AppRelease: Equatable, Sendable {
    public let version: AppVersion
    public let page: URL
    public let download: URL
    /// The SHA-256 fingerprint GitHub calculated when the file was published.
    public let digest: String
    /// The file with the signature of the download. Nil when there is none: this version cannot be installed.
    public let signature: URL?

    private struct Answer: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
            let digest: String?
        }
        let tag_name: String
        let html_url: URL
        let draft: Bool
        let assets: [Asset]
    }

    /// Accepts only a zip file of the same repository, with its fingerprint.
    public init(gitHub data: Data, repository: URL) throws {
        let place = repository.absoluteString + "/releases/"
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              !answer.draft,
              let version = AppVersion(answer.tag_name),
              answer.html_url.absoluteString.hasPrefix(place),
              let asset = answer.assets.first(where: { $0.name.hasSuffix(".zip") }),
              asset.browser_download_url.absoluteString.hasPrefix(place + "download/"),
              let digest = asset.digest, digest.hasPrefix("sha256:") else {
            throw UpdateError.noDownload
        }
        self.version = version
        page = answer.html_url
        download = asset.browser_download_url
        self.digest = String(digest.dropFirst("sha256:".count))
        signature = answer.assets.first { $0.name == asset.name + ".sig" }?.browser_download_url
            .inside(place + "download/")
    }
}

private extension URL {
    func inside(_ place: String) -> URL? { absoluteString.hasPrefix(place) ? self : nil }
}

public enum UpdateInstaller {
    /// Puts the app of a downloaded release in the place of the current one, which stays as it is
    /// when something is wrong. Returns the identifier of the new app.
    @discardableResult
    public static func install(
        _ archive: Data, signature: Data, key: Curve25519.Signing.PublicKey, of release: AppRelease, over current: URL
    ) throws -> String {
        let files = FileManager.default
        let folder = current.deletingLastPathComponent()
        // macOS runs an app that was never moved from Downloads in a temporary, read-only place.
        guard !current.path.contains("/AppTranslocation/"), files.isWritableFile(atPath: folder.path),
              let staging = try? files.url(
                  for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true
              ) else { throw UpdateError.cannotReplace }
        defer { try? files.removeItem(at: staging) }

        let fingerprint = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        guard fingerprint == release.digest.lowercased() else { throw UpdateError.damaged }
        guard let signature = Data(base64Encoded: signature, options: .ignoreUnknownCharacters),
              key.isValidSignature(signature, for: archive) else { throw UpdateError.notGenuine }
        let app = try unpack(archive, in: staging)
        guard let bundle = Bundle(url: app), let identifier = bundle.bundleIdentifier,
              (bundle.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == release.version,
              isSigned(app) else { throw UpdateError.damaged }
        guard runsHere(bundle) else { throw UpdateError.notForThisMac }

        do {
            _ = try files.replaceItemAt(current, withItemAt: app, options: .usingNewMetadataOnly)
        } catch {
            throw UpdateError.cannotReplace
        }
        return identifier
    }

    /// macOS keeps the settings by identifier: a copy built with another one would lose them.
    public static func carrySettings(from old: String, to new: String) {
        let defaults = UserDefaults.standard
        guard old != new, let settings = defaults.persistentDomain(forName: old),
              defaults.persistentDomain(forName: new)?.isEmpty != false else { return }
        defaults.setPersistentDomain(settings, forName: new)
    }

    private static func unpack(_ archive: Data, in staging: URL) throws -> URL {
        let files = FileManager.default
        let zip = staging.appendingPathComponent("update.zip")
        let content = staging.appendingPathComponent("content")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, content.path]
        ditto.standardError = FileHandle.nullDevice
        do {
            try archive.write(to: zip)
            try ditto.run()
        } catch {
            throw UpdateError.cannotReplace
        }
        ditto.waitUntilExit()
        let apps = (try? files.contentsOfDirectory(at: content, includingPropertiesForKeys: [.isDirectoryKey]))?
            .filter { $0.pathExtension == "app" && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        guard ditto.terminationStatus == 0, let apps, apps.count == 1 else { throw UpdateError.damaged }
        return apps[0]
    }

    private static func isSigned(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    private static func runsHere(_ bundle: Bundle) -> Bool {
        #if arch(arm64)
        let processor = NSBundleExecutableArchitectureARM64
        #else
        let processor = NSBundleExecutableArchitectureX86_64
        #endif
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let needed = (bundle.infoDictionary?["LSMinimumSystemVersion"] as? String).flatMap(AppVersion.init)
        guard let current = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)") else {
            return false
        }
        return bundle.executableArchitectures?.contains(NSNumber(value: processor)) == true
            && needed.map { $0 <= current } != false
    }
}
