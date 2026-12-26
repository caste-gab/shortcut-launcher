import AppKit
import UniformTypeIdentifiers

struct FoundFile: Identifiable, Equatable, Sendable {
    let url: URL
    let isFolder: Bool
    let modified: Date
    /// The way from the home folder, such as "Documents › Work".
    let folder: String
    /// Without capitals and accents. Bytes are searched much faster than text, at every letter typed.
    fileprivate let plainName: [UInt8]
    fileprivate let plainFolder: [UInt8]

    var id: String { url.path }
    var name: String { url.lastPathComponent }

    /// Chosen by the kind of file: reading the icon of the file itself would open it.
    @MainActor var icon: NSImage {
        let kind = isFolder ? .folder : UTType(filenameExtension: url.pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: kind)
    }

    fileprivate init(url: URL, isFolder: Bool, modified: Date, folder: String, plainFolder: [UInt8]) {
        self.url = url
        self.isFolder = isFolder
        self.modified = modified
        self.folder = folder
        self.plainFolder = plainFolder
        plainName = plain(url.lastPathComponent)
    }
}

private func plain(_ text: String) -> [UInt8] {
    Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8)
}

private extension [UInt8] {
    /// Where the word appears, looking from `start`.
    func position(of word: [UInt8], from start: Int = 0) -> Int? {
        withUnsafeBytes { text in
            word.withUnsafeBytes { word in
                guard start < text.count, let base = text.baseAddress,
                      let found = memmem(base + start, text.count - start, word.baseAddress!, word.count) else { return nil }
                return UnsafeRawPointer(found) - base
            }
        }
    }
}

enum FileSearch {
    /// Written at the start of a search to look only for files.
    static let mark: Character = "!"

    /// What follows the mark, or nil when the user is not looking for files.
    static func query(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.first == mark else { return nil }
        return text.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lower is better. Nil when a word of the search is missing.
    fileprivate static func score(_ file: FoundFile, words: [[UInt8]]) -> Int? {
        var total = 0
        var isInName = false
        for word in words {
            if let position = file.plainName.position(of: word) {
                isInName = true
                let end = position + word.count
                if position == 0 {
                    total += end == file.plainName.count || file.plainName[end] == UInt8(ascii: ".") ? 0 : 1
                } else {
                    total += startsWord(word, in: file, at: position) ? 2 : 3
                }
            } else if file.plainFolder.position(of: word) != nil {
                total += 4
            } else {
                return nil
            }
        }
        // A folder that matches by itself must not list everything it contains.
        return isInName ? total : nil
    }

    static func matches(_ file: FoundFile, query: String) -> Bool {
        score(file, words: words(of: query)) != nil
    }

    fileprivate static func words(of query: String) -> [[UInt8]] {
        query.split(whereSeparator: \.isWhitespace).map { plain(String($0)) }.filter { !$0.isEmpty }
    }

    /// "Report" starts a word in "My report", "My_Report", and "MyReport2026".
    private static func startsWord(_ word: [UInt8], in file: FoundFile, at first: Int) -> Bool {
        let name = Array(file.name.utf8)
        // Letters with accents take more bytes in the real name, where capitals are then out of reach.
        let showsCapitals = name.count == file.plainName.count
        var position: Int? = first
        while let start = position {
            let (previous, current) = (file.plainName[start - 1], file.plainName[start])
            if !isWritten(previous) || isDigit(previous) != isDigit(current) { return true }
            if showsCapitals, isCapital(name[start]), !isCapital(name[start - 1]) { return true }
            position = file.plainName.position(of: word, from: start + 1)
        }
        return false
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }
    private static func isCapital(_ byte: UInt8) -> Bool { (65...90).contains(byte) }
    /// A letter or a number. Every byte above 127 belongs to a letter of another alphabet.
    private static func isWritten(_ byte: UInt8) -> Bool { isDigit(byte) || (97...122).contains(byte) || byte > 127 }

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

/// The names of the files and folders in the home folder of the user. They stay in memory: nothing is saved.
///
/// The index of Spotlight misses many files, and only finds the start of a word.
final class FileIndex: @unchecked Sendable {
    /// Stands for the home folder where the user sees the place of a file.
    static let homeName = "~"
    private static let mostFiles = 400_000
    private static let mostResults = 50
    /// Made by tools, not by the user.
    private static let generated: Set<String> = ["node_modules", "__pycache__", "venv", "Pods", "DerivedData"]
    /// Folders that the Finder shows as a single file.
    private static let packages: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "imovielibrary", "bundle", "framework", "plugin",
        "xcodeproj", "xcworkspace", "playground", "pages", "numbers", "key", "rtfd", "logicx", "band"
    ]

    private struct Place {
        let url: URL
        let folder: String
        let plainFolder: [UInt8]
    }

    private let home: URL
    private let lock = NSLock()
    // All protected by the lock.
    private var files: [FoundFile] = []
    private var reading: Task<Void, Never>?
    private var onProgress: @Sendable () -> Void = {}

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// Reads the home folder again. Meanwhile the files already known can be searched, and `onProgress`
    /// tells when there are more.
    func refresh(onProgress: @escaping @Sendable () -> Void) async {
        let task = lock.withLock {
            self.onProgress = onProgress
            if let reading { return reading }
            let task = Task { [self] in
                await withCheckedContinuation { done in
                    // macOS stops the reading while it asks for a permission, so it needs a thread of its own.
                    DispatchQueue.global(qos: .userInitiated).async {
                        self.read()
                        done.resume()
                    }
                }
            }
            reading = task
            return task
        }
        await task.value
    }

    func find(_ query: String) async -> [FoundFile] {
        let words = FileSearch.words(of: query)
        guard !words.isEmpty else { return [] }
        let files = lock.withLock { self.files }
        return await Task.detached(priority: .userInitiated) { () -> [FoundFile] in
            var found: [(file: FoundFile, score: Int)] = []
            for file in files {
                if let score = FileSearch.score(file, words: words) { found.append((file, score)) }
            }
            guard !Task.isCancelled else { return [] }
            found.sort { $0.score == $1.score ? $0.file.modified > $1.file.modified : $0.score < $1.score }
            // The newest copy of each file first: projects and backups repeat the same names many times.
            var names: Set<[UInt8]> = []
            var copies: [FoundFile] = []
            var results: [FoundFile] = []
            for (file, _) in found where results.count < Self.mostResults {
                if names.insert(file.plainName).inserted { results.append(file) } else { copies.append(file) }
            }
            return Array((results + copies).prefix(Self.mostResults))
        }.value
    }

    /// Goes one level at a time, so the files closer to the home folder are known first.
    private func read() {
        var found: [FoundFile] = []
        var places = [Place(url: home, folder: Self.homeName, plainFolder: [])]
        let cloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        places.append(Place(url: cloud, folder: "iCloud Drive", plainFolder: plain("iCloud Drive")))
        var lastProgress = Date()
        var next = 0
        while next < places.count, found.count < Self.mostFiles {
            let place = places[next]
            next += 1
            autoreleasepool {
                for file in contents(of: place) {
                    found.append(file)
                    guard file.isFolder, isOpened(file, in: place) else { continue }
                    let isTop = place.folder == Self.homeName
                    places.append(Place(
                        url: file.url,
                        folder: isTop ? file.name : "\(place.folder) › \(file.name)",
                        plainFolder: place.plainFolder + [UInt8(ascii: "/")] + file.plainName
                    ))
                }
            }
            if Date().timeIntervalSince(lastProgress) > 0.3 {
                publish(found, isComplete: false)
                lastProgress = Date()
            }
        }
        publish(found, isComplete: true)
    }

    private func contents(of place: Place) -> [FoundFile] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey]
        let urls = try? FileManager.default.contentsOfDirectory(
            at: place.url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
        return (urls ?? []).map { url in
            let values = try? url.resourceValues(forKeys: keys)
            return FoundFile(
                url: url,
                isFolder: values?.isDirectory == true && !Self.packages.contains(url.pathExtension.lowercased()),
                modified: values?.contentModificationDate ?? .distantPast,
                folder: place.folder,
                plainFolder: place.plainFolder
            )
        }
    }

    /// The Library belongs to the apps, except for the drive in the cloud, which is read on its own.
    private func isOpened(_ folder: FoundFile, in place: Place) -> Bool {
        !Self.generated.contains(folder.name) && !(place.folder == Self.homeName && folder.name == "Library")
    }

    private func publish(_ found: [FoundFile], isComplete: Bool) {
        let onProgress = lock.withLock {
            // While reading again, fewer files than before would make some results disappear for a moment.
            if isComplete || found.count > files.count { files = found }
            if isComplete { reading = nil }
            return self.onProgress
        }
        onProgress()
    }
}
