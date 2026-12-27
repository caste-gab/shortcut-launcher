import AppKit
import Combine

struct InstalledApplication: Identifiable, Equatable, Sendable {
    /// The name shown by the Finder.
    let name: String
    /// Its names in the other languages of the user, who may search for "Calcolatrice" or "Calculator".
    var otherNames: [String] = []
    let url: URL

    var id: URL { url }
}

/// The apps installed on this Mac. The list is not saved or sent anywhere.
@MainActor
final class ApplicationCatalog: ObservableObject {
    /// What the Finder shows as "Applications", the user's own folder, and what macOS keeps elsewhere:
    /// Safari in a system volume of its own, the Finder and some tools among the system services.
    nonisolated static let places = [
        "/Applications",
        "/System/Applications",
        "/System/Cryptexes/App/System/Applications",
        "/System/Library/CoreServices/Finder.app",
        "/System/Library/CoreServices/Applications",
        NSHomeDirectory() + "/Applications"
    ].map { URL(fileURLWithPath: $0, isDirectory: true) }

    @Published private(set) var applications: [InstalledApplication]
    private var refreshing: Task<Void, Never>?

    init(applications: [InstalledApplication] = []) {
        self.applications = applications
    }

    /// Looks for the apps again in the background, keeping the current ones meanwhile.
    func refresh() {
        guard refreshing == nil else { return }
        refreshing = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) {
                Self.scan(Self.places, languages: Locale.preferredLanguages)
            }.value
            guard let self else { return }
            if found != applications { applications = found }
            refreshing = nil
        }
    }

    /// Each place is a folder with apps or a single app.
    nonisolated static func scan(_ places: [URL], languages: [String]) -> [InstalledApplication] {
        // Some apps sit in a folder of their own; deeper ones are parts of other software.
        let deepestLevel = 3
        var found: [URL: InstalledApplication] = [:]
        for place in places {
            if place.pathExtension == "app" {
                guard FileManager.default.fileExists(atPath: place.path) else { continue }
                found[place] = application(at: place, languages: languages)
                continue
            }
            guard let contents = FileManager.default.enumerator(
                at: place,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            while let url = contents.nextObject() as? URL {
                if contents.level >= deepestLevel { contents.skipDescendants() }
                guard url.pathExtension == "app", found[url] == nil else { continue }
                found[url] = application(at: url, languages: languages)
            }
        }
        return found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func application(at url: URL, languages: [String]) -> InstalledApplication {
        let shown = FileManager.default.displayName(atPath: url.path)
        let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
        var names = Set([url.deletingPathExtension().lastPathComponent])
        names.formUnion(localizedNames(at: url, languages: languages))
        names.remove(name)
        return InstalledApplication(name: name, otherNames: names.sorted(), url: url)
    }

    /// Read from the files: the system only gives the name in the first language of the user.
    private nonisolated static func localizedNames(at url: URL, languages: [String]) -> [String] {
        let resources = url.appendingPathComponent("Contents/Resources", isDirectory: true)
        let table = NSDictionary(contentsOf: resources.appendingPathComponent("InfoPlist.loctable"))
        return Set(languages.compactMap { $0.split(separator: "-").first.map(String.init) }).compactMap { language in
            let strings = table?[language] as? [String: Any] ?? NSDictionary(
                contentsOf: resources.appendingPathComponent("\(language).lproj/InfoPlist.strings")
            ) as? [String: Any]
            return strings?["CFBundleDisplayName"] as? String ?? strings?["CFBundleName"] as? String
        }
    }
}

/// The five apps that match best, in the order of `launchOrder`, then by name. `uses` says how much each one is opened,
/// by its path.
func matchingApplications(
    _ applications: [InstalledApplication], query: String, uses: [String: Double] = [:]
) -> [InstalledApplication] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return [] }

    return applications.enumerated()
        .compactMap { offset, application in
            launchRank(of: [application.name] + application.otherNames, for: term)
                .map { (order: launchOrder(rank: $0, uses: uses[application.url.path]), offset: offset, application: application) }
        }
        .sorted {
            if $0.order != $1.order { return $0.order < $1.order }
            let order = $0.application.name.localizedCaseInsensitiveCompare($1.application.name)
            return order == .orderedSame ? $0.offset < $1.offset : order == .orderedAscending
        }
        .prefix(5)
        .map(\.application)
}

/// Sorts what to launch, the lowest first: the exact name, then what the user opens more, then names that start with
/// the search, then names with a word that starts with it. To come before the start of a name, a word in the middle of
/// another one has to be opened ten times as much.
func launchOrder(rank: Int, uses: Double?) -> (Int, Double, Int) {
    (rank < 0 ? 0 : 1, -(uses ?? 0) * (rank > 0 ? 1 : 10), rank)
}

/// How well something to launch answers a search, by the best of its names: -1 when it is the whole name.
/// A match in the middle of a word does not count: it would put unrelated results before the web search.
func launchRank(of names: [String], for term: String) -> Int? {
    names.compactMap { name in
        if name.compare(term, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return -1 }
        return searchRank(of: name, for: term).flatMap { $0 < 2 ? $0 : nil }
    }.min()
}
