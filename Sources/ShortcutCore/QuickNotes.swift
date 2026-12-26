import Foundation

/// A line of the file with the notes.
public struct QuickNote: Equatable, Identifiable, Sendable {
    let line: Int
    public let text: String
    /// The line as it is in the file, to put it back.
    let source: Data

    public init(line: Int, text: String, source: Data) {
        self.line = line
        self.text = text
        self.source = source
    }

    public var id: String { "\(line)-\(text)" }

    /// The plain one, and those that some keyboards and macOS write in its place.
    private static let quotationMarks: Set<Character> = ["\"", "“", "”", "„", "«", "»"]

    /// What follows the quotation mark that starts a note, empty when there is only the mark. Nil when the text is
    /// about something else, or when every mark is closed: that is how to search the web for the exact words.
    public static func text(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first, quotationMarks.contains(first),
              text.filter(quotationMarks.contains).count % 2 == 1 else { return nil }
        return oneLine(String(text.dropFirst()))
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// The notes in a text file, one for each line that starts with "- ". The file belongs to the user, who can also
/// write in it with other apps, so everything else in it stays as it is, byte for byte.
public struct NoteFile: Sendable {
    public let url: URL

    private static let mark = Data("- ".utf8)
    private static let lineEnd = UInt8(ascii: "\n")

    public init(url: URL) {
        self.url = url
    }

    /// The last note comes first.
    public func notes() throws -> [QuickNote] {
        try lines().enumerated().reversed().compactMap { Self.note(in: $0.element, line: $0.offset) }
    }

    public func add(_ text: String) throws {
        let data = try read()
        var addition = Self.mark + Data(QuickNote.oneLine(text).utf8) + [Self.lineEnd]
        if let last = data?.last, last != Self.lineEnd { addition.insert(Self.lineEnd, at: 0) }
        guard data != nil else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try addition.write(to: url, options: .withoutOverwriting)
            return
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: addition)
    }

    /// False when the note is no longer in the file.
    public func remove(_ note: QuickNote) throws -> Bool {
        var lines = try lines()
        // The file may have changed since the note was read.
        let isSame = { (line: Data) in Self.note(in: line, line: 0)?.text == note.text }
        let isInPlace = lines.indices.contains(note.line) && isSame(lines[note.line])
        guard let line = isInPlace ? note.line : lines.lastIndex(where: isSame) else { return false }
        lines.remove(at: line)
        try write(lines)
        return true
    }

    /// Puts back a removed note where it was.
    public func restore(_ note: QuickNote) throws {
        var lines = try lines()
        lines.insert(note.source, at: min(note.line, lines.count))
        try write(lines)
    }

    /// Nil when there is no file yet.
    private func read() throws -> Data? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        // Writing in a file with another encoding would spoil it.
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else {
            throw CocoaError(.fileReadInapplicableStringEncoding, userInfo: [NSURLErrorKey: url])
        }
        return data
    }

    private func lines() throws -> [Data] {
        try (read() ?? Data()).split(separator: Self.lineEnd, omittingEmptySubsequences: false).map { Data($0) }
    }

    private func write(_ lines: [Data]) throws {
        // Writing over a link would replace it with a file.
        try Data(lines.joined(separator: [Self.lineEnd])).write(to: url.resolvingSymlinksInPath(), options: .atomic)
    }

    private static func note(in source: Data, line: Int) -> QuickNote? {
        guard source.starts(with: mark) else { return nil }
        let text = String(decoding: source.dropFirst(mark.count), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : QuickNote(line: line, text: text, source: source)
    }
}
