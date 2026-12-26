import Foundation
import ShortcutCore

/// The notes of the user, kept in a text file of theirs.
@MainActor
final class NoteBook: ObservableObject {
    private static let key = "notesFile"

    @Published private(set) var notes: [QuickNote] = []
    /// The notes removed since the app was opened, to put them back. The last one is the last removed.
    @Published private var removed: [QuickNote] = []
    @Published private(set) var url: URL

    private let defaults: UserDefaults
    private var file: NoteFile { NoteFile(url: url) }

    init(standardFile: URL, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        url = defaults.string(forKey: Self.key).map { URL(fileURLWithPath: $0) } ?? standardFile
    }

    var lastRemoved: QuickNote? { removed.last }

    /// The user may have written in the file with another app.
    func read() {
        notes = (try? file.notes()) ?? []
    }

    /// Each change says whether it reached the file.
    func add(_ text: String) -> Bool {
        change { try file.add(text); return true }
    }

    func remove(_ note: QuickNote) -> Bool {
        change {
            guard try file.remove(note) else { return false }
            removed.append(note)
            return true
        }
    }

    func restore() -> Bool {
        change {
            guard let note = removed.last else { return false }
            try file.restore(note)
            removed.removeLast()
            return true
        }
    }

    /// A text file, or a folder that will hold one. The notes already written stay in the old file.
    func choose(_ choice: URL) throws {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: choice.path, isDirectory: &isFolder)
        let url = isFolder.boolValue ? choice.appendingPathComponent(tr("Appunti") + ".txt") : choice
        let notes = try NoteFile(url: url).notes()
        defaults.set(url.path, forKey: Self.key)
        self.url = url
        self.notes = notes
        removed = []
    }

    private func change(_ action: () throws -> Bool) -> Bool {
        defer { read() }
        return (try? action()) ?? false
    }
}
