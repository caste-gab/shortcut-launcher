import AppKit
import ShortcutCore
import SwiftUI

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) rethrows {
    guard try condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NoteChecks-\(UUID().uuidString)", isDirectory: true)

func content(_ url: URL) -> String { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? "nothing" }

func file(_ name: String, _ text: String? = nil) -> NoteFile {
    let url = folder.appendingPathComponent(name)
    if let text { try! Data(text.utf8).write(to: url) }
    return NoteFile(url: url)
}

func checkRequests() {
    let texts = [
        "\"comprare il latte", "  \"  Tè alle 5  ", "\"a\nb", "“aperta da macOS", "«aperta", "\"", " \" ", "\"leggere \"Il nome della rosa\"",
        "comprare il latte", "nota pane", "", "dire \"ciao"
    ]
    check(
        texts.map(QuickNote.text)
            == ["comprare il latte", "Tè alle 5", "a b", "aperta da macOS", "aperta", "", "", "leggere \"Il nome della rosa\"", nil, nil, nil, nil],
        "a note is what follows an open quotation mark, and the other searches are left alone"
    )
    check(
        ["\"frase esatta\"", "\"frase esatta\" libro", "\"una\" \"due\"", "“frase esatta”", "\"\""].allSatisfy { QuickNote.text(in: $0) == nil },
        "closed quotation marks still search the web for the exact words"
    )
}

func checkFile() throws {
    let new = file("new/inside/notes.txt")
    try check(new.notes().isEmpty, "a file that does not exist yet has no notes")
    try new.add("comprare il latte")
    try new.add("chiamare\nAnna")
    check(content(new.url) == "- comprare il latte\n- chiamare Anna\n", "each note is a line, in a file made with the first one")
    try check(new.notes().map(\.text) == ["chiamare Anna", "comprare il latte"], "the last note comes first")

    let mine = "# Lista\r\n\r\n- pane\r\nUna riga mia\r\n  - rientrata\r\n-senza spazio\r\n- \r\n- uova 🥚\r\n- pane"
    let other = file("mine.md", mine)
    try check(other.notes().map(\.text) == ["pane", "uova 🥚", "pane"], "only the lines of a list are notes")
    try other.add("sale")
    check(content(other.url) == mine + "\n- sale\n", "a note is added on a line of its own, and the rest does not change")
    let bread = try other.notes()[3]
    try check(other.remove(bread), "a note can be removed")
    check(
        content(other.url) == (mine + "\n- sale\n").replacingOccurrences(of: "# Lista\r\n\r\n- pane\r\n", with: "# Lista\r\n\r\n"),
        "only its line goes away, also when another note says the same"
    )
    try other.restore(bread)
    check(content(other.url) == mine + "\n- sale\n", "and it can come back where it was, byte for byte")

    let changed = file("changed.txt", "- uno\n- due\n- tre\n")
    let two = try changed.notes()[1]
    try Data("- zero\n- uno\n- due\n- tre\n".utf8).write(to: changed.url)
    try check(changed.remove(two) && content(changed.url) == "- zero\n- uno\n- tre\n", "a note that moved in the meantime is found again")
    try check(!changed.remove(two) && content(changed.url) == "- zero\n- uno\n- tre\n", "one that is no longer there removes nothing else")

    let link = folder.appendingPathComponent("link.txt")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: changed.url)
    try check(NoteFile(url: link).remove(changed.notes()[0]), "a note is removed through a link")
    try check(
        FileManager.default.destinationOfSymbolicLink(atPath: link.path) == changed.url.path && content(changed.url) == "- zero\n- uno\n",
        "which stays a link"
    )

    let foreign = folder.appendingPathComponent("foreign.txt")
    for (name, data) in [("UTF-16", "- uno\n".data(using: .utf16)!), ("UTF-16 without a mark", "- uno\n".data(using: .utf16LittleEndian)!), ("Latin", "- caffè\n".data(using: .isoLatin1)!)] {
        try data.write(to: foreign)
        let refuses = [{ try NoteFile(url: foreign).add("due") }, { _ = try NoteFile(url: foreign).notes() }].allSatisfy { action in
            do { try action(); return false } catch { return true }
        }
        try check(refuses && Data(contentsOf: foreign) == data, "a file in \(name) is refused instead of being spoiled")
    }
}

@MainActor
func book(_ name: String, _ text: String? = nil) -> NoteBook {
    let suite = "NoteChecks-\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    return NoteBook(standardFile: file(name, text).url, defaults: UserDefaults(suiteName: suite)!)
}

@MainActor
func checkBook() throws {
    let notes = book("book.txt")
    check(notes.add("uno") && notes.add("due") && notes.notes.map(\.text) == ["due", "uno"], "the notes of the user are listed as they are added")
    check(notes.remove(notes.notes[1]) && notes.remove(notes.notes[0]) && notes.notes.isEmpty, "they can be removed")
    check(notes.lastRemoved?.text == "due" && notes.restore() && notes.lastRemoved?.text == "uno" && notes.restore(), "and put back, from the last one")
    check(content(notes.url) == "- uno\n- due\n" && notes.lastRemoved == nil && !notes.restore(), "until the file is as it was")

    let chosen = folder.appendingPathComponent("chosen", isDirectory: true)
    try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
    let suite = UserDefaults(suiteName: "NoteChecks-book.txt")!
    _ = notes.remove(notes.notes[0])
    try notes.choose(chosen)
    check(notes.url.deletingLastPathComponent().path == chosen.path && notes.url.pathExtension == "txt" && notes.notes.isEmpty, "a folder gets a file of its own")
    check(notes.lastRemoved == nil, "a note removed from a file does not come back in another")
    check(notes.add("tre") && content(notes.url) == "- tre\n" && content(folder.appendingPathComponent("book.txt")) == "- uno\n", "the notes go in the chosen file, and the old file stays")
    check(NoteBook(standardFile: folder, defaults: suite).url == notes.url, "the choice is remembered")

    let old = notes.url
    let latin = folder.appendingPathComponent("latin.txt")
    try "caffè".data(using: .isoLatin1)!.write(to: latin)
    do { try notes.choose(latin); check(false, "a file that cannot be read is refused") } catch { check(notes.url == old, "a file that cannot be read is refused") }

    let locked = folder.appendingPathComponent("locked", isDirectory: true)
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
    let closed = NoteBook(standardFile: locked.appendingPathComponent("notes.txt"), defaults: UserDefaults(suiteName: "NoteChecks-locked")!)
    check(!closed.add("persa"), "a note that cannot be saved says so")
}

func describe(_ results: [SearchResult]) -> [String] {
    results.map { result in
        switch result {
        case .newNote(let text): "+\(text)"
        case .note(let note): "note \(note.text)"
        case .restoreNote(let note): "back \(note.text)"
        case .notesFile: "file"
        case .application(let application): "app \(application.name)"
        case .shortcut(let shortcut): "shortcut \(shortcut.name)"
        case .site: "site"
        case .web: "web"
        default: "other"
        }
    }
}

@MainActor
func checkSearch() {
    let app = InstalledApplication(name: "Note", url: URL(fileURLWithPath: "/Applications/Note.app"))
    var reads = 0
    let model = WebSearchModel(engine: .google, applications: [app], options: SearchOptions(takesNotes: true))
    model.readNotes = { reads += 1 }
    model.query = "note"
    check(reads == 0 && describe(model.results) == ["app Note", "web"] && !model.isAboutNotes, "the file is not read for the other searches")
    model.query = "\""
    check(reads == 1 && model.results.isEmpty && model.message == .writeNote && model.isAboutNotes, "without notes the mark says to write one")
    let hintHeight = model.size.height
    model.query = "\"pane e latte"
    check(reads == 1 && describe(model.results) == ["+pane e latte"] && model.message == nil, "after it there is only the new note")
    check(model.size.height == hintHeight, "and the capsule stays as tall as it was")
    model.query = "\"pane e latte\""
    check(describe(model.results) == ["web"], "closed quotation marks search the web")

    let notes = (1...9).reversed().map { QuickNote(line: $0, text: $0 == 3 ? "Latte di soia" : "appunto \($0)", source: Data()) }
    model.notes = notes
    model.notesFile = URL(fileURLWithPath: "/tmp/notes.txt")
    model.query = "\"latte"
    check(describe(model.results) == ["+latte", "note Latte di soia"], "the notes with the same words are listed under it")
    model.query = "\""
    check(
        describe(model.results) == ["note appunto 9", "note appunto 8", "note appunto 7", "note appunto 6", "note appunto 5", "note appunto 4", "file"],
        "the mark alone lists the last notes, and the file with all of them"
    )
    model.moveSelection(by: 1)
    model.removedNote = notes[1]
    model.notes.remove(at: 1)
    check(describe(model.results).dropFirst(5) == ["note Latte di soia", "back appunto 8", "file"] && model.selection == 0, "a removed note can be put back")
    model.notes = []
    check(describe(model.results) == ["back appunto 8"] && model.message == nil, "also when it was the only one")
    model.show(.noteNotSaved)
    check(model.results.isEmpty && model.message == .noteNotSaved && model.query == "\"", "a problem is said without losing the text")
    model.query = "\"x"
    check(model.message == nil && describe(model.results).first == "+x", "and writing again tries again")

    let off = WebSearchModel(engine: .google, applications: [], options: SearchOptions())
    off.query = "\"pane"
    check(describe(off.results) == ["web"] && !off.isAboutNotes, "they can be turned off")
}

@MainActor
func checkCapsule() throws {
    func settle(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let event = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }
    var panel: NSPanel? { NSApp.windows.compactMap { $0 as? FloatingCapsulePanel }.first(where: \.isVisible) }
    func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: panel!.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        NSApp.postEvent(event, atStart: false)
        settle(0.15)
    }
    func write(_ text: String) {
        let editor = panel!.firstResponder as! NSTextView
        editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        settle(0.15)
    }
    var copied: [String] = []
    var opened: [URL] = []
    func capsule(_ notes: NoteBook) -> WebSearchCoordinator {
        WebSearchCoordinator(
            engine: { .google }, options: { SearchOptions(takesNotes: true) }, size: { 1 }, copy: { copied.append($0) },
            timers: TimerCenter(defaults: UserDefaults(suiteName: "NoteChecks-timers")!), notes: notes, catalog: ApplicationCatalog()
        )
    }
    let notes = book("capsule.txt", "- vecchio\n")
    let search = capsule(notes)
    func open() { search.toggle { opened.append($0) }; settle(0.3) }

    open(); write("\"comprare il latte"); press(36)
    check(panel == nil && content(notes.url) == "- vecchio\n- comprare il latte\n", "Return saves the note and closes the capsule")
    try Data("- vecchio\n- da un altro programma\n".utf8).write(to: notes.url)
    open(); write("\""); press(51, .command)
    check(panel != nil && content(notes.url) == "- vecchio\n", "Command-Delete removes the chosen note, read again from the file")
    press(125); press(36)
    check(panel != nil && content(notes.url) == "- vecchio\n- da un altro programma\n", "Return on the removed note puts it back")
    press(36)
    check(panel == nil && copied == ["da un altro programma"], "Return on a note copies it")
    open(); write("\""); press(125); press(125); press(36)
    check(panel == nil && opened == [notes.url], "the last row opens the file")

    let locked = capsule(NoteBook(standardFile: folder.appendingPathComponent("locked/notes.txt"), defaults: UserDefaults(suiteName: "NoteChecks-locked")!))
    locked.toggle { _ in }; settle(0.3); write("\"importante"); press(36)
    check((panel?.firstResponder as? NSTextView)?.string == "\"importante", "a note that cannot be saved stays in the capsule")
    locked.close()
}

@main
@MainActor
enum NoteChecks {
    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.set("it", forKey: AppLanguage.key)
        defer {
            UserDefaults.standard.removeObject(forKey: AppLanguage.key)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.appendingPathComponent("locked").path)
            try? FileManager.default.removeItem(at: folder)
        }
        if CommandLine.arguments.contains("--windows") {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("locked"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
            UserDefaults.standard.set(false, forKey: Motion.key)
            try checkCapsule()
            UserDefaults.standard.removeObject(forKey: Motion.key)
        } else {
            checkRequests()
            try checkFile()
            try checkBook()
            checkSearch()
        }
    }
}
