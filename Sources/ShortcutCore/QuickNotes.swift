import Foundation

/// A note of the user: a Markdown file.
public struct QuickNote: Equatable, Identifiable, Sendable {
    /// The name of its file.
    public let name: String
    public let text: String
    public let date: Date

    public init(name: String, text: String, date: Date) {
        self.name = name
        self.text = text
        self.date = date
    }

    public var id: String { name }

    /// The first line, as it reads without the marks of Markdown.
    public var title: String { lines.first ?? (name as NSString).deletingPathExtension }

    /// The second line, when there is one.
    public var detail: String? { lines.dropFirst().first }

    private var lines: [String] {
        Array(text.split(whereSeparator: \.isNewline).lazy.map(Self.plain).filter { !$0.isEmpty }.prefix(2))
    }

    private static func plain(_ line: Substring) -> String {
        var line = String(line)
            .replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        for mark in [#"^\s*(#{1,6}|>|[-*+]|\d+[.)])(\s+(\[[ xX]\])?|$)"#, #"\*\*|__|~~|`|(?<!\w)[*_]|[*_](?!\w)"#] {
            line = line.replacingOccurrences(of: mark, with: "", options: .regularExpression)
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// The plain one, and those that some keyboards and macOS write in its place.
    private static let quotationMarks: Set<Character> = ["\"", "“", "”", "„", "«", "»"]

    /// What follows the quotation mark that starts a note, empty when there is only the mark. Nil when the text is
    /// about something else, or when every mark is closed: that is how to search the web for the exact words.
    public static func text(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first, quotationMarks.contains(first),
              text.filter(quotationMarks.contains).count % 2 == 1 else { return nil }
        return text.dropFirst().split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// The Markdown files in a folder. The folder belongs to the user, who can also change them with other apps.
public struct NoteFolder: Sendable {
    public let url: URL

    /// Enough for a folder of notes, and quick to read also in one with thousands of files.
    private static let mostNotes = 500
    private static let longestNote = 1_000_000
    private static let fileExtension = "md"
    private static let pictures = "images"

    public init(url: URL) {
        self.url = url
    }

    public func file(of note: QuickNote) -> URL {
        url.appendingPathComponent(note.name)
    }

    /// The last changed comes first.
    public func notes() throws -> [QuickNote] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles
            )
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        var dated: [(name: String, date: Date)] = files
            .filter { $0.pathExtension.lowercased() == Self.fileExtension }
            .map { (name: $0.lastPathComponent, date: Self.date(of: $0)) }
        dated.sort { first, second in
            first.date != second.date
                ? first.date > second.date
                : first.name.localizedStandardCompare(second.name) == .orderedDescending
        }
        return dated
            .prefix(Self.mostNotes)
            .compactMap { note(named: $0.name) }
    }

    /// Nil when there is no such note, or it is not text.
    public func note(named name: String) -> QuickNote? {
        let file = url.appendingPathComponent(name)
        let values = try? file.resolvingSymlinksInPath().resourceValues(
            forKeys: [.isRegularFileKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        )
        guard let values, values.isRegularFile == true, values.fileSize ?? 0 <= Self.longestNote else { return nil }
        guard values.ubiquitousItemDownloadingStatus != .notDownloaded else {
            // Waiting for iCloud would stop the app: the note will be there the next time.
            try? FileManager.default.startDownloadingUbiquitousItem(at: file)
            return nil
        }
        guard let data = try? Data(contentsOf: file), !data.contains(0), let text = String(data: data, encoding: .utf8) else { return nil }
        return QuickNote(name: name, text: text, date: Self.date(of: file))
    }

    @discardableResult
    public func add(_ text: String) throws -> QuickNote {
        let text = text + "\n"
        let title = QuickNote(name: "", text: text, date: Date()).title
        return try create(freeName(like: Self.fileName(for: title)), text: text)
    }

    /// If another app changed the note after it was read, that version is kept beside the new one.
    public func save(_ text: String, as note: QuickNote) throws -> QuickNote {
        if let current = self.note(named: note.name)?.text, current != note.text, current != text {
            try create(freeName(like: note.name), text: current)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Writing over a link would replace it with a file.
        try Data(text.utf8).write(to: file(of: note).resolvingSymlinksInPath(), options: .atomic)
        return QuickNote(name: note.name, text: text, date: Self.date(of: file(of: note)))
    }

    /// Puts back a removed note, with its date and, when it is still free, its name.
    public func restore(_ note: QuickNote) throws {
        let back = try create(freeName(like: note.name), text: note.text)
        try FileManager.default.setAttributes([.modificationDate: note.date], ofItemAtPath: file(of: back).path)
    }

    /// Copies a picture beside the notes. Gives its path as Markdown writes it, from the folder of the notes.
    public func addPicture(from file: URL) throws -> String {
        try addPicture(named: file.deletingPathExtension().lastPathComponent, fileExtension: file.pathExtension.lowercased()) {
            try FileManager.default.copyItem(at: file, to: $0)
        }
    }

    public func addPicture(png: Data) throws -> String {
        let date = Date().formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)
        ))
        return try addPicture(named: "image-\(date)", fileExtension: "png") { try png.write(to: $0, options: .withoutOverwriting) }
    }

    private func addPicture(named name: String, fileExtension: String, write: (URL) throws -> Void) throws -> String {
        let folder = url.appendingPathComponent(Self.pictures, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Without spaces, accents, and brackets, which other apps read in different ways in a link.
        let plain = name.folding(options: .diacriticInsensitive, locale: nil)
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-").prefix(60)
        let base = plain.isEmpty ? "image" : String(plain)
        var candidate = "\(base).\(fileExtension)"
        var number = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = "\(base)-\(number).\(fileExtension)"
            number += 1
        }
        try write(folder.appendingPathComponent(candidate))
        return "\(Self.pictures)/\(candidate)"
    }

    @discardableResult
    private func create(_ name: String, text: String) throws -> QuickNote {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let file = url.appendingPathComponent(name)
        try Data(text.utf8).write(to: file, options: .withoutOverwriting)
        return QuickNote(name: name, text: text, date: Self.date(of: file))
    }

    private func freeName(like name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        var candidate = "\(base).\(Self.fileExtension)"
        var number = 2
        while FileManager.default.fileExists(atPath: url.appendingPathComponent(candidate).path) {
            candidate = "\(base) \(number).\(Self.fileExtension)"
            number += 1
        }
        return candidate
    }

    /// The title, without what a file name cannot have and what would hide the file.
    private static func fileName(for title: String) -> String {
        var name = title
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".- "))
        // The disk counts bytes, not characters.
        while name.count > 60 || name.utf8.count > 200 { name.removeLast() }
        return name.isEmpty ? tr("Appunti") : name.trimmingCharacters(in: .whitespaces)
    }

    private static func date(of file: URL) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? .distantPast
    }
}

extension NoteFolder {
    /// Version 0.7.0 kept every note in one text file, as a line that starts with "- ". Makes a file for each of
    /// them, all or none, and does not touch the old one.
    public func takeNotes(from oldFile: URL) throws {
        let date = Self.date(of: oldFile)
        let texts = try String(contentsOf: oldFile, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("- ") }
            .map { $0.dropFirst(2).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var created: [URL] = []
        do {
            for (index, text) in texts.enumerated() {
                let file = file(of: try add(text))
                created.append(file)
                // The last line was the last note.
                let age = Double(texts.count - 1 - index)
                try FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(-age)], ofItemAtPath: file.path)
            }
        } catch {
            created.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }
}
