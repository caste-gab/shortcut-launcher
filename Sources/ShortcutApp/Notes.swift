import AppKit
import ShortcutCore

/// Something the user drags or pastes in a note.
enum NotePicture {
    case file(URL)
    case png(Data)
}

/// The notes of the user, each in a Markdown file.
@MainActor
final class NoteBook: ObservableObject {
    private static let pictures = NSCache<NSString, NSImage>()
    private static let folderKey = "notesFolder"
    /// The text file chosen in version 0.7.0.
    private static let oldFileKey = "notesFile"

    @Published private(set) var notes: [QuickNote] = []
    /// The notes removed since the app was opened, to put them back. The last one is the last removed.
    private var removed: [QuickNote] = []
    @Published private var folder: NoteFolder

    private let support: URL
    private let defaults: UserDefaults
    private let trash: (URL) throws -> Void

    /// `support` is the folder of the app, which holds the notes until the user chooses another place.
    init(
        support: URL,
        defaults: UserDefaults = .standard,
        trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        self.support = support
        self.defaults = defaults
        self.trash = trash
        folder = NoteFolder(
            url: defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? support.appendingPathComponent("Notes", isDirectory: true)
        )
    }

    var url: URL { folder.url }
    /// In the folder of the app, and not in one that the user has chosen.
    var isInOwnFolder: Bool { folder.url.standardizedFileURL.path.hasPrefix(support.standardizedFileURL.path + "/") }
    var lastRemoved: QuickNote? { removed.last }

    /// The user may have changed the files with another app.
    func read() {
        takeOldNotes()
        notes = (try? folder.notes()) ?? []
    }

    /// The note as it is now in its file.
    func current(_ note: QuickNote) -> QuickNote? {
        folder.note(named: note.name)
    }

    /// Each change says whether it reached the disk. Nil when the note could not be saved.
    @discardableResult
    func add(_ text: String) -> QuickNote? {
        var note: QuickNote?
        return change { note = try folder.add(text) } ? note : nil
    }

    /// Nil when the note could not be saved.
    func save(_ text: String, as note: QuickNote) -> QuickNote? {
        try? folder.save(text, as: note)
    }

    /// The path of a picture for the text of a note. Nil when it could not be saved.
    func addPicture(_ picture: NotePicture) -> String? {
        switch picture {
        case .file(let url): try? folder.addPicture(from: url)
        case .png(let data): try? folder.addPicture(png: data)
        }
    }

    /// The picture at a path written in a note, no larger than it can be seen.
    func picture(at path: String) -> NSImage? {
        let url = folder.url.appendingPathComponent(path.removingPercentEncoding ?? path)
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
        guard let date else { return nil }
        let key = "\(url.path) \(date.timeIntervalSince1970)" as NSString
        if let known = Self.pictures.object(forKey: key) { return known }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1_600
              ] as CFDictionary) else { return nil }
        // Pictures of the screen have two dots for each point.
        let picture = NSImage(cgImage: image, size: CGSize(width: image.width / 2, height: image.height / 2))
        Self.pictures.setObject(picture, forKey: key)
        return picture
    }

    func remove(_ note: QuickNote) -> Bool {
        // What is in the file now is what has to come back.
        guard let note = current(note) else { return false }
        return change {
            try trash(folder.file(of: note))
            removed.append(note)
        }
    }

    func restore() -> Bool {
        guard let note = removed.last else { return false }
        return change {
            try folder.restore(note)
            removed.removeLast()
        }
    }

    /// The notes already written stay in the old folder.
    func choose(_ url: URL) throws {
        // Unlike a folder still to be made, one the user can choose is there.
        _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
        guard FileManager.default.isWritableFile(atPath: url.path) else { throw CocoaError(.fileWriteNoPermission) }
        takeOldNotes()
        defaults.set(url.path, forKey: Self.folderKey)
        folder = NoteFolder(url: url)
        removed = []
        read()
    }

    private func change(_ action: () throws -> Void) -> Bool {
        defer { read() }
        do {
            try action()
            return true
        } catch {
            return false
        }
    }

    /// Runs every time: the user may go back to the old version for a while, and write there.
    private func takeOldNotes() {
        let old = support.appendingPathComponent("notes.txt")
        if FileManager.default.fileExists(atPath: old.path) {
            var number = 1
            var kept: URL
            repeat {
                kept = support.appendingPathComponent(number == 1 ? "notes-old.txt" : "notes-old \(number).txt")
                number += 1
            } while FileManager.default.fileExists(atPath: kept.path)
            // Renamed first: a file that kept its name would be taken again and again.
            if (try? FileManager.default.moveItem(at: old, to: kept)) != nil, (try? folder.takeNotes(from: kept)) == nil {
                try? FileManager.default.moveItem(at: kept, to: old)
            }
        }
        // This one is not ours to rename.
        if let chosen = defaults.string(forKey: Self.oldFileKey), (try? folder.takeNotes(from: URL(fileURLWithPath: chosen))) != nil {
            defaults.removeObject(forKey: Self.oldFileKey)
        }
    }
}

/// Today 18:00, tomorrow 09:00, or 5 Jan 2027 09:00, in the language of the app and with the hours of the Mac.
func shortDate(_ date: Date) -> String {
    let format = DateFormatter()
    let region = Locale.current.region.map { "_\($0.identifier)" } ?? ""
    format.locale = Locale(identifier: currentLanguageCode() + region)
    format.dateStyle = .medium
    format.timeStyle = .short
    format.doesRelativeDateFormatting = true
    return format.string(from: date)
}
