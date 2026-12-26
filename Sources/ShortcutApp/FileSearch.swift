import AppKit
import CoreServices
import UniformTypeIdentifiers

struct FoundFile: Identifiable, Equatable, Sendable {
    let url: URL
    let isFolder: Bool
    /// When the user last opened it, or else changed it.
    let lastUsed: Date

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var folderName: String { FileManager.default.displayName(atPath: url.deletingLastPathComponent().path) }

    /// Chosen by the kind of file: reading the icon of the file itself would open it.
    @MainActor var icon: NSImage {
        let kind = isFolder ? .folder : UTType(filenameExtension: url.pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: kind)
    }
}

/// Finds files and folders by name with the index of Spotlight. Nothing is saved or sent anywhere.
enum FileSearch {
    typealias Find = @Sendable (String) async -> [FoundFile]

    static let shortestQuery = 2

    static func find(_ query: String) async -> [FoundFile] {
        await find(query, in: places(home: FileManager.default.homeDirectoryForCurrentUser))
    }

    static func find(_ query: String, in places: [URL]) async -> [FoundFile] {
        guard query.count >= shortestQuery, let search = SpotlightSearch(condition(for: query), in: places) else { return [] }
        return await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { matchingFiles(search.run(), query: query) }.value
        } onCancel: {
            search.stop()
        }
    }

    /// The folders of the user. The Library belongs to the apps, except for the drives in the cloud.
    static func places(home: URL) -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: home, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
        )) ?? []
        return folders.filter { $0.lastPathComponent != "Library" && $0.hasDirectoryPath }
            + ["Mobile Documents/com~apple~CloudDocs", "CloudStorage"].map {
                home.appendingPathComponent("Library/" + $0, isDirectory: true)
            }
    }

    /// Every word of the search must start a word of the name.
    static func condition(for query: String) -> String {
        words(of: query).map { word in
            let text = word.map { "\\\"*".contains($0) ? "\\\($0)" : String($0) }.joined()
            return "(kMDItemFSName == \"\(text)*\"cdw)"
        }.joined(separator: " && ")
    }

    fileprivate static func words(of query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// macOS hides the files of these folders until the user allows the app to see them. It asks once.
    /// Returns false when a folder was refused. It waits for the answer: never call it on the main thread.
    static func requestAccess() -> Bool {
        [FileManager.SearchPathDirectory.documentDirectory, .desktopDirectory, .downloadsDirectory]
            .compactMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }
            .map { folder in
                do {
                    _ = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                    return true
                } catch {
                    return (error as? CocoaError)?.code != .fileReadNoPermission
                }
            }
            .allSatisfy { $0 }
    }
}

/// The best files first: names that start with the search, then the last used.
func matchingFiles(_ files: [FoundFile], query: String) -> [FoundFile] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
    guard term.count >= FileSearch.shortestQuery else { return [] }
    let words = FileSearch.words(of: term)

    return files
        .filter { file in
            guard !isInnerPart(file.url) else { return false }
            let nameWords = wordStarts(of: file.name)
            return words.allSatisfy { word in nameWords.contains { $0.range(of: word, options: options) != nil } }
        }
        .map { (file: $0, startsWithTerm: $0.name.range(of: term, options: options) != nil) }
        .sorted {
            $0.startsWithTerm == $1.startsWithTerm ? $0.file.lastUsed > $1.file.lastUsed : $0.startsWithTerm
        }
        .map(\.file)
}

/// The name from the start of each of its words: "MyReport_2026" gives "MyReport_2026", "Report_2026", and "2026".
private func wordStarts(of name: String) -> [Substring] {
    var starts: [Substring] = []
    var previous: Character?
    for index in name.indices {
        let character = name[index]
        let isWord = character.isLetter || character.isNumber
        let followsWord = previous.map { $0.isLetter || $0.isNumber } ?? false
        let changes = previous.map { ($0.isLowercase && character.isUppercase) || $0.isNumber != character.isNumber } ?? true
        if previous == nil || (isWord && (!followsWord || changes)) { starts.append(name[index...]) }
        previous = character
    }
    return starts
}

/// Files inside apps, photo libraries, and the hidden or generated folders of projects.
private func isInnerPart(_ url: URL) -> Bool {
    let packages: Set<String> = ["app", "photoslibrary", "musiclibrary", "tvlibrary", "bundle", "framework", "xcodeproj", "lproj"]
    let folders = url.deletingLastPathComponent().pathComponents
    return url.lastPathComponent.hasPrefix(".") || folders.contains {
        $0.hasPrefix(".") || $0 == "node_modules" || packages.contains(($0 as NSString).pathExtension.lowercased())
    }
}

/// One search in the index of Spotlight, which can be stopped from another thread.
private final class SpotlightSearch: @unchecked Sendable {
    private static let mostResults = 400
    private let query: MDQuery

    init?(_ condition: String, in places: [URL]) {
        let text = "(\(condition)) && kMDItemContentTypeTree != \"com.apple.application\""
        let order = [kMDItemLastUsedDate, kMDItemFSContentChangeDate].compactMap { $0 } as CFArray
        // Collected during the search: asking for them one file at a time is slow.
        let details = [kMDItemContentType, kMDItemLastUsedDate, kMDItemFSContentChangeDate]
            .compactMap { $0 } as CFArray
        guard let query = MDQueryCreate(kCFAllocatorDefault, text as CFString, details, order) else { return nil }
        for name in [kMDItemLastUsedDate, kMDItemFSContentChangeDate].compactMap({ $0 }) {
            MDQuerySetSortOptionFlagsForAttribute(query, name, kMDQueryReverseSortOrderFlag.rawValue)
        }
        MDQuerySetSearchScope(query, places as CFArray, 0)
        MDQuerySetMaxCount(query, Self.mostResults)
        self.query = query
    }

    func run() -> [FoundFile] {
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            func value(_ name: CFString) -> Any? {
                MDQueryGetAttributeValueOfResultAtIndex(query, name, index)
                    .map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
            }
            // The index has no list of paths: each one comes from its file.
            guard let pointer = MDQueryGetResultAtIndex(query, index),
                  let path = MDItemCopyAttribute(
                      Unmanaged<MDItem>.fromOpaque(pointer).takeUnretainedValue(), kMDItemPath
                  ) as? String else { return nil }
            return FoundFile(
                url: URL(fileURLWithPath: path),
                isFolder: value(kMDItemContentType) as? String == UTType.folder.identifier,
                lastUsed: value(kMDItemLastUsedDate) as? Date ?? value(kMDItemFSContentChangeDate) as? Date ?? .distantPast
            )
        }
    }

    func stop() {
        MDQueryStop(query)
    }
}
