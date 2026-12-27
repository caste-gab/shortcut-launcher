import AppKit
import ShortcutCore
import PDFKit
import Quartz
import SwiftUI

func check(_ condition: @autoclosure () throws -> Bool, _ message: String) rethrows {
    guard try condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("NoteChecks-\(UUID().uuidString)", isDirectory: true)

func content(_ url: URL) -> String { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? "nothing" }

/// What is in a folder, as "name: text".
func files(_ folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        .map { "\($0): \(content(folder.appendingPathComponent($0)))" }
}

func write(_ text: String, _ name: String, in folder: URL, minutesAgo: Double = 0) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appendingPathComponent(name)
    try Data(text.utf8).write(to: url)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60 * minutesAgo)], ofItemAtPath: url.path)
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

func checkTitles() {
    let texts = [
        "comprare il latte\n", "\n\n# Spesa\n- [ ] pane\n- [x] latte\n", "- [ ] **pane** e `burro`\n", "> citazione\n\n1. primo", "## \n", "Riga con # e - dentro\naltro *testo*", "![gatto](images/g.png)\nvedi [sito](https://example.com)"
    ]
    let notes = texts.map { QuickNote(name: "Il file.md", text: $0, date: Date()) }
    check(
        notes.map { [$0.title, $0.detail ?? "nil"] } == [
            ["comprare il latte", "nil"], ["Spesa", "pane"], ["pane e burro", "nil"], ["citazione", "primo"], ["Il file", "nil"], ["Riga con # e - dentro", "altro testo"], ["vedi sito", "nil"]
        ],
        "a note is listed by its first two lines, without the marks of Markdown"
    )
}

func checkFolder() throws {
    let folder = root.appendingPathComponent("new/inside", isDirectory: true)
    let notes = NoteFolder(url: folder)
    try check(notes.notes().isEmpty, "a folder that does not exist yet has no notes")
    let milk = try notes.add("comprare il latte")
    try notes.add("comprare il latte")
    try notes.add("a/b: \"c\"?")
    try notes.add("..nascosto")
    try notes.add(String(repeating: "👨‍👩‍👧‍👦", count: 100))
    try notes.add("///")
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    check(milk.name == "comprare il latte.md" && content(folder.appendingPathComponent(milk.name)) == "comprare il latte\n", "each note is a Markdown file with its name")
    check(Set(names).isSuperset(of: ["comprare il latte 2.md", "a-b- \"c\"?.md", "nascosto.md"]) && names.count == 6, "also when the name is taken, or a file cannot have it")

    let mine = root.appendingPathComponent("mine", isDirectory: true)
    try write("# Vecchio\n", "vecchio.md", in: mine, minutesAgo: 60)
    try write("Nuovo\r\ncon due righe", "nuovo.md", in: mine, minutesAgo: 1)
    try write("altro", "altro.txt", in: mine)
    try write("nascosto", ".nascosto.md", in: mine)
    try "caffè".data(using: .isoLatin1)!.write(to: mine.appendingPathComponent("latin.md"))
    try FileManager.default.createDirectory(at: mine.appendingPathComponent("cartella.md"), withIntermediateDirectories: true)
    let other = NoteFolder(url: mine)
    try check(other.notes().map(\.name) == ["nuovo.md", "vecchio.md"], "the last changed comes first, and what is not a readable Markdown file is left out")

    let before = files(mine)
    var note = try other.notes()[1]
    note = try other.save("# Vecchio\n\ncon altro", as: note)
    check(content(mine.appendingPathComponent("vecchio.md")) == "# Vecchio\n\ncon altro" && files(mine).count == before.count, "a changed note is saved in its file")
    try check(other.notes().first?.name == "vecchio.md", "and becomes the first")
    try write("# Vecchio\n\ndal telefono", "vecchio.md", in: mine)
    note = try other.save("# Vecchio\n\ndal Mac", as: note)
    try check(
        content(mine.appendingPathComponent("vecchio.md")) == "# Vecchio\n\ndal Mac"
            && content(mine.appendingPathComponent("vecchio 2.md")) == "# Vecchio\n\ndal telefono",
        "when another app changed it in the meantime, both versions are kept"
    )
    try FileManager.default.removeItem(at: mine.appendingPathComponent("vecchio 2.md"))

    let date = note.date
    try FileManager.default.removeItem(at: mine.appendingPathComponent("vecchio.md"))
    try other.restore(note)
    let back = try other.notes().first { $0.name == "vecchio.md" }
    check(back?.text == note.text && abs(back!.date.timeIntervalSince(date)) < 1, "a removed note comes back as it was, with its date")
    try other.restore(note)
    check(content(mine.appendingPathComponent("vecchio 2.md")) == note.text, "without replacing a new note with the same name")

    let link = mine.appendingPathComponent("link.md")
    try write("vero", "vero.md", in: root)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("vero.md"))
    _ = try other.save("cambiato", as: QuickNote(name: "link.md", text: "vero", date: Date()))
    check(content(root.appendingPathComponent("vero.md")) == "cambiato" && (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil, "a link stays a link")
}

/// A picture of one color.
func picture(_ width: Int, _ height: Int) -> Data {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<width { for y in 0..<height { image.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
    return image.representation(using: .png, properties: [:])!
}

func checkPictures() throws {
    let folder = NoteFolder(url: root.appendingPathComponent("pictures", isDirectory: true))
    let source = root.appendingPathComponent("La mia (foto) è qui.PNG")
    try picture(4, 4).write(to: source)
    let first = try folder.addPicture(from: source), second = try folder.addPicture(from: source)
    check(first == "images/La-mia-foto-e-qui.png" && second == "images/La-mia-foto-e-qui-2.png", "a picture is copied beside the notes, with a name that Markdown can read \(first)")
    try check(Data(contentsOf: folder.url.appendingPathComponent(first)) == Data(contentsOf: source), "as it is")
    let pasted = try folder.addPicture(png: picture(4, 4))
    check(pasted.hasPrefix("images/image-") && pasted.hasSuffix(".png") && FileManager.default.fileExists(atPath: folder.url.appendingPathComponent(pasted).path), "also one that was only copied")
    try folder.add("uno")
    try check(folder.notes().count == 1, "the folder of the pictures is not a note")
}

@MainActor var trash: [URL] = []

@MainActor
func book(_ name: String) throws -> NoteBook {
    let suite = "NoteChecks-\(name)"
    UserDefaults().removePersistentDomain(forName: suite)
    let support = root.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    return NoteBook(support: support, defaults: UserDefaults(suiteName: suite)!) { url in
        trash.append(url)
        try FileManager.default.removeItem(at: url)
    }
}

@MainActor
func checkBook() throws {
    let notes = try book("book")
    check(notes.add("uno") != nil && notes.add("due") != nil && Set(notes.notes.map(\.title)) == ["uno", "due"], "the notes of the user are listed as they are added")
    let one = notes.notes.first { $0.title == "uno" }!, two = notes.notes.first { $0.title == "due" }!
    // Written by the editor after the list was read.
    try write("uno, cambiato", "uno.md", in: notes.url)
    check(notes.remove(one) && notes.remove(two) && notes.notes.isEmpty && trash.map(\.lastPathComponent) == ["uno.md", "due.md"], "a removed note goes to the Trash")
    check(!notes.remove(two), "a note that is no longer there cannot be removed")
    check(notes.lastRemoved?.title == "due" && notes.restore() && notes.lastRemoved?.title == "uno, cambiato" && notes.restore() && !notes.restore(), "they come back from the last one")
    check(files(notes.url) == ["due.md: due\n", "uno.md: uno, cambiato"], "as they were when they were removed")

    let chosen = root.appendingPathComponent("chosen", isDirectory: true)
    try write("# Già qui", "mia.md", in: chosen)
    let old = notes.url
    try notes.choose(chosen)
    check(notes.url.path == chosen.path && notes.notes.map(\.title) == ["Già qui"] && files(old).count == 2, "another folder shows its notes, and the old ones stay where they are")
    check(NoteBook(support: root, defaults: UserDefaults(suiteName: "NoteChecks-book")!).url.path == chosen.path, "the choice is remembered")
    do { try notes.choose(root.appendingPathComponent("missing")); check(false, "a folder that cannot be read is refused") } catch { check(notes.url.path == chosen.path, "a folder that cannot be read is refused") }

    try FileManager.default.createDirectory(at: root.appendingPathComponent("locked"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
    let closed = NoteBook(support: root.appendingPathComponent("locked"), defaults: UserDefaults(suiteName: "NoteChecks-locked")!)
    check(closed.add("persa") == nil, "a note that cannot be saved says so")
}

/// Version 0.7.0 kept the notes as lines of one text file.
@MainActor
func checkOldNotes() throws {
    let notes = try book("old")
    let support = root.appendingPathComponent("old", isDirectory: true)
    try write("\n- primo\nUna riga mia\n- secondo\n- primo\n", "notes.txt", in: support, minutesAgo: 10)
    notes.read()
    check(notes.notes.map(\.title) == ["primo", "secondo", "primo"], "the notes of the old file become files, in the same order")
    check(files(support).contains { $0.hasPrefix("notes-old.txt: \n- primo\nUna riga mia") } && !files(support).contains { $0.hasPrefix("notes.txt") }, "the old file is kept with another name")
    _ = notes.remove(notes.notes[0])
    notes.read()
    check(notes.notes.count == 2, "they are taken only once")
    try write("- terzo\n", "notes.txt", in: support)
    notes.read()
    check(notes.notes.map(\.title).contains("terzo") && files(support).contains { $0.hasPrefix("notes-old 2.txt") }, "going back to the old version for a while loses nothing")

    let other = try book("oldchosen")
    let mine = root.appendingPathComponent("lista.md")
    try write("# Lista\n- pane\n", "lista.md", in: root)
    let defaults = UserDefaults(suiteName: "NoteChecks-oldchosen")!
    defaults.set(mine.path, forKey: "notesFile")
    other.read()
    other.read()
    check(other.notes.map(\.title) == ["pane"] && content(mine) == "# Lista\n- pane\n" && defaults.string(forKey: "notesFile") == nil, "a file chosen by the user is read once and left as it is")
}

func checkMarkdown() {
    /// Each part as "style: text", with its marks between angle brackets.
    func read(_ text: String) -> [String] {
        markdownSpans(in: text).map { span in
            var part = (text as NSString).substring(with: span.range)
            for mark in span.marks.reversed() where mark.length > 0 {
                let range = NSRange(location: mark.location - span.range.location, length: mark.length)
                part = (part as NSString).replacingCharacters(in: range, with: "‹\((part as NSString).substring(with: range))›")
            }
            return "\(span.style): \(part)"
        }
    }
    func expect(_ text: String, _ spans: [String], _ message: String) {
        check(read(text) == spans, "\(message)\(read(text) == spans ? "" : "\n  \(read(text))")")
    }
    expect("# Uno\n### Tre\n#niente\n####### troppi\n# ", ["heading(1): ‹# ›Uno", "heading(3): ‹### ›Tre", "heading(1): ‹# ›"], "titles have one to six marks and a space")
    expect("**grasso** e *corsivo*, __grasso__ _corsivo_ ~~tolto~~", [
        "bold: ‹**›grasso‹**›", "bold: ‹__›grasso‹__›", "struck: ‹~~›tolto‹~~›", "italic: ‹*›corsivo‹*›", "italic: ‹_›corsivo‹_›"
    ], "bold, italic, and struck text")
    expect("***tutti***", ["bold: ‹***›tutti‹***›", "italic: ‹***›tutti‹***›"], "bold and italic together")
    expect("**a _b_** c", ["bold: ‹**›a _b_‹**›", "italic: ‹_›b‹_›"], "or one in the other")
    expect("2 * 3 * 4, nome_di_file, ** no **, a*b", [], "stars and lines used for something else are left alone")
    expect("usa `**codice**` qui", ["code: ‹`›**codice**‹`›"], "nothing is read inside code")
    expect("```swift\n# non un titolo\n```\n# titolo", ["codeBlock: ‹```swift›\n# non un titolo\n‹```›", "heading(1): ‹# ›titolo"], "nor in a block of code")
    expect("a\n```\n- b\n", ["codeBlock: ‹```›\n- b\n"], "which can still be open")
    expect("- uno\n  * due\n12. tre\n\t- quattro\n-no", [
        "bullet(level: 0): ‹- ›uno", "bullet(level: 1): ‹  * ›due", "number(\"12.\", level: 0): ‹12. ›tre", "bullet(level: 2): ‹\t- ›quattro"
    ], "lists, also inside others")
    expect("- [ ] fare\n- [x] fatto\n- ", ["task(isDone: false, level: 0): ‹- [ ] ›fare", "task(isDone: true, level: 0): ‹- [x] ›fatto", "bullet(level: 0): ‹- ›"], "things to do and done")
    expect("---\n* * *\n--", ["rule: ‹---›", "rule: ‹* * *›"], "lines that divide")
    expect("> detto\n[sito](https://example.com) e https://example.com/a_b_c", [
        "quote: ‹> ›detto", "link(\"https://example.com\"): ‹[›sito‹](https://example.com)›", "link(\"https://example.com/a_b_c\"): https://example.com/a_b_c"
    ], "quotes and links")
    expect("👨‍👩‍👧 **è** ok\r\n# Tè", ["bold: ‹**›è‹**›", "heading(1): ‹# ›Tè"], "characters of any length do not move the styles")
    expect("![gatto](images/g.png)\nun ![x](images/g.png) qui\n![web](https://example.com/a.png)", [
        "image(\"images/g.png\"): ‹![gatto](images/g.png)›", "link(\"images/g.png\"): ‹[›x‹](images/g.png)›", "link(\"https://example.com/a.png\"): ‹[›web‹](https://example.com/a.png)›"
    ], "a picture has a line of its own, and those of the web are only links")
    let long = String(repeating: "- [ ] **a** _b_ `c` ~~d~~ [e](https://f)\n", count: 2_000)
    let start = Date()
    _ = markdownSpans(in: long)
    check(Date().timeIntervalSince(start) < 1, "a long note is quick to read (\(Int(Date().timeIntervalSince(start) * 1000)) ms)")

    let returns: [(String, String, MarkdownReturn?)] = [
        ("- pane", "", .next("- ")), ("  * pane", "", .next("  * ")), ("- [x] fatto", "", .next("- [ ] ")), ("9. nove", "", .next("10. ")), ("> detto", "", .next("> ")),
        ("- ", "", .end), ("- [ ] ", "", .end), ("3) ", "", .end), ("- ", "pane", .next("- ")), ("testo", "", nil), ("", "", nil), ("-", "", nil), ("# Titolo", "", nil)
    ]
    let wrong = returns.filter { markdownReturn(before: $0.0, after: $0.1) != $0.2 }.map(\.0)
    check(wrong.isEmpty, "Return goes on with a list, and ends it on an empty line \(wrong)")
}

func describe(_ results: [SearchResult]) -> [String] {
    results.map { result in
        switch result {
        case .newNote(let text): "+\(text)"
        case .note(let note, let reminder): "\(reminder == nil ? "note" : "bell") \(note.title)"
        case .newReminder(_, let request): "remind \(request.title)"
        case .restoreNote(let note): "back \(note.title)"
        case .notesFolder: "folder"
        case .guide(let item): "\(item.example)|\(item.text ?? "settings")"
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
    check(reads == 0 && describe(model.results) == ["app Note", "web"] && !model.isAboutNotes, "the folder is not read for the other searches")
    model.query = "\""
    check(reads == 1 && model.results.isEmpty && model.message == .writeNote && model.isAboutNotes, "without notes the mark says to write one")
    let hintHeight = model.size.height
    model.query = "\"pane e latte"
    check(reads == 1 && describe(model.results) == ["+pane e latte"] && model.message == nil, "after it there is only the new note")
    check(model.size.height == hintHeight, "and the capsule stays as tall as it was")
    model.query = "\"pane e latte\""
    check(describe(model.results) == ["web"], "closed quotation marks search the web")

    let notes = (1...9).reversed().map { QuickNote(name: "\($0).md", text: $0 == 3 ? "# Spesa\nLatte di soia" : "appunto \($0)", date: Date()) }
    model.notes = notes
    model.notesFolder = URL(fileURLWithPath: "/tmp/Notes")
    model.query = "\"latte"
    check(describe(model.results) == ["+latte", "note Spesa"], "the notes with the same words are listed under it")
    model.query = "\""
    check(
        describe(model.results) == ["note appunto 9", "note appunto 8", "note appunto 7", "note appunto 6", "note appunto 5", "note appunto 4", "folder"],
        "the mark alone lists the last notes, and the folder with all of them"
    )
    model.moveSelection(by: 1)
    model.removedNote = notes[1]
    model.notes.remove(at: 1)
    check(describe(model.results).dropFirst(5) == ["note Spesa", "back appunto 8", "folder"] && model.selection == 0, "a removed note can be put back")
    model.removedNote = nil
    model.reminders = ["2.md": Date() + 900, "6.md": Date() + 60, "gone.md": Date() + 5]
    check(describe(model.results) == ["bell appunto 6", "bell appunto 2", "note appunto 9", "note appunto 7", "note appunto 5", "note appunto 4", "folder"], "the notes that are about to ring come first, also an old one")
    model.query = "\"chiamare Anna tra 20 minuti"
    check(describe(model.results) == ["remind chiamare Anna", "+chiamare Anna tra 20 minuti"], "an hour in a note offers to remind it")
    UserDefaults.standard.set("en", forKey: AppLanguage.key)
    model.query = "\"bere acqua tra 1 minuto"
    check(describe(model.results) == ["remind bere acqua", "+bere acqua tra 1 minuto"], "in Italian also when the app is in English")
    UserDefaults.standard.set("it", forKey: AppLanguage.key)
    model.query = "\"chiamare Anna domani"
    check(describe(model.results) == ["+chiamare Anna domani", "remind chiamare Anna"], "after the note alone, when there is only a day")
    model.query = "\""
    model.reminders = [:]
    model.removedNote = notes[1]
    model.notes = []
    check(describe(model.results) == ["back appunto 8"] && model.message == nil, "also when it was the only one")
    model.show(.noteNotSaved)
    check(model.results.isEmpty && model.message == .noteNotSaved && model.query == "\"", "a problem is said without losing the text")
    model.query = "\"x"
    check(model.message == nil && describe(model.results).first == "+x", "and writing again tries again")

    let guide = WebSearchModel(engine: .google, applications: [app], options: SearchOptions(calculates: true, startsTimers: true, takesNotes: true, findsFiles: true, keywords: SearchKeyword.starters))
    guide.query = "?"
    check(
        describe(guide.results) == ["cal|", "\"comprare il latte|\"", "\"chiamare Anna alle 18|\"", "!fattura|!", "timer 10 min tè|timer ", "sveglio 2 ore|sveglio ", "15% di 80|15% di 80", "10 km in miglia|10 km in miglia", "yt gatti|yt "],
        "the question mark lists what the capsule can do \(describe(guide.results))"
    )
    // Each example has to do what it says.
    let kinds = guide.results.map { result -> String in
        guard case .guide(let item) = result else { return "" }
        guide.query = item.example
        defer { guide.query = "?" }
        return switch guide.results.first {
        case .newNote: "note"
        case .newReminder: "reminder"
        case .startTimer: "timer"
        case .keepAwake: "awake"
        case .calculation: "calculation"
        case .conversion: "conversion"
        case .site: "site"
        case nil: "files"
        default: "search"
        }
    }
    check(kinds == ["search", "note", "reminder", "files", "timer", "awake", "calculation", "conversion", "site"], "and every example works \(kinds)")
    guard case .guide(let filesItem) = guide.results[3] else { fatalError("FAIL: the files are in the guide") }
    check(filesItem.detail.contains("⌘ L"), "the guide says the hotkey that opens a file \(filesItem.detail)")
    guide.query = "??"
    check(describe(guide.results) == ["web"], "other questions are ordinary searches")
    let plain = WebSearchModel(engine: .google, applications: [], options: SearchOptions())
    plain.query = "?"
    check(describe(plain.results) == ["cal|", "!fattura|settings"], "what is off is not there, and the files say where to turn them on")

    let off = WebSearchModel(engine: .google, applications: [], options: SearchOptions())
    off.query = "\"pane"
    check(describe(off.results) == ["web"] && !off.isAboutNotes, "they can be turned off")
}

@MainActor
func checkStyles() {
    let view = MarkdownTextView()
    view.show("# Titolo\n**grasso** e *corsivo* ***tutti***\n- [x] fatto\n> detto\n```\ncodice\n```\n[sito](https://example.com) `x` normale")
    func look(of word: String) -> String {
        let range = (view.string as NSString).range(of: word)
        let values = view.textStorage!.attributes(at: range.location, effectiveRange: nil)
        let font = values[.font] as! NSFont, traits = font.fontDescriptor.symbolicTraits
        return [
            "\(Int(font.pointSize))", traits.contains(.bold) ? "bold" : nil, traits.contains(.italic) ? "italic" : nil, traits.contains(.monoSpace) ? "mono" : nil,
            values[.strikethroughStyle] == nil ? nil : "struck", values[.underlineStyle] == nil ? nil : "underlined", (values[.foregroundColor] as! NSColor).alphaComponent < 1 ? "grey" : nil
        ].compactMap { $0 }.joined(separator: " ")
    }
    let words = ["Titolo", "grasso", "corsivo", "tutti", "fatto", "detto", "codice", "sito", "normale"]
    check(
        words.map(look) == ["26 bold", "14 bold", "14 italic", "14 bold italic", "14 struck grey", "14 grey", "13 mono", "14 underlined", "14"],
        "the text looks like what it means \(words.map(look))"
    )
    check(view.shownText == "Titolo\ngrasso e corsivo tutti\nfatto\ndetto\n\ncodice\n\nsito x normale", "without its marks")

    func cursor(_ word: String, _ offset: Int = 0) { view.setSelectedRange(NSRange(location: (view.string as NSString).range(of: word).location + offset, length: 0)) }
    cursor("grasso", 2)
    check(view.shownText.contains("\n**grasso** e corsivo tutti\n"), "the marks around some words come back with the cursor")
    cursor("sito", 1)
    check(view.shownText.contains("\ngrasso e") && view.shownText.hasSuffix("[sito](https://example.com) x normale"), "and go away with it")
    view.selectAll(nil)
    check(!view.shownText.contains("*"), "not when all the text is chosen")

    view.show("uno\n# Due\n- tre")
    cursor("# Due")
    check(view.selectedRange().location == 6, "the cursor does not stop before a mark that is not seen")
    view.moveLeft(nil)
    check(view.selectedRange().location == 3, "going back from the start of a title it reaches the line above")
    view.moveRight(nil)
    check(view.selectedRange().location == 6, "and going on it comes back")
    view.deleteBackward(nil)
    check(view.string == "uno\nDue\n- tre" && look(of: "Due") == "14", "deleting there makes it ordinary text")
    cursor("tre")
    view.insertTab(nil)
    check(view.string == "uno\nDue\n  - tre" && view.selectedRange().location == 12, "Tab moves an item inside the one above")
    view.insertBacktab(nil)
    check(view.string == "uno\nDue\n- tre", "Shift-Tab brings it back")

    func type(_ text: String) -> (String, String) {
        view.show("")
        for letter in text { if letter == "\n" { view.insertNewline(nil) } else { view.insertText(String(letter), replacementRange: view.selectedRange()) } }
        return (view.string, view.shownText)
    }
    check(type("# Ciao\n- pane\nlatte\n\nfine") == ("# Ciao\n- pane\n- latte\nfine", "Ciao\npane\nlatte\nfine"), "titles and lists take their look while they are written")
    check(type("1. uno\ndue") == ("1. uno\n2. due", "uno\ndue") && type("- [x] a\nb") == ("- [x] a\n- [ ] b", "a\nb"), "Return goes on with numbers and things to do")
    check(type("```\n- a\nb").0 == "```\n- a\nb", "but not inside code")
    check(type("**a** b").1 == "a b" && type("**a**").1 == "**a**", "bold is seen as soon as the cursor leaves it")
    check(type("\"a\" -- c...").0 == "\"a\" -- c...", "quotation marks and dashes stay as they are written")

    view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
    view.show("a\n- [ ] pane\n  - [x] uova")
    let first = view.boxCenter(ofLineAt: 2)!, second = view.boxCenter(ofLineAt: 13)!
    check(second.x > first.x && second.y > first.y + 10, "the boxes are one under the other, and an inner one is more to the right")
    check(view.clickBox(at: first) && view.clickBox(at: second) && view.string == "a\n- [x] pane\n  - [ ] uova", "a click on a box changes it")
    check(!view.clickBox(at: CGPoint(x: 200, y: first.y)), "a click on the text does not")

    let long = (1...1_500).map { "- [ ] riga **\($0)** con `codice`" }.joined(separator: "\n")
    view.show(long)
    let start = Date()
    for _ in 1...10 { view.insertText("a", replacementRange: view.selectedRange()) }
    let time = Int(Date().timeIntervalSince(start) * 100)
    check(time < 100, "writing in a long note is quick (\(time) ms for each letter)")
}

@MainActor
func checkEditorPictures() throws {
    let notes = try book("editor pictures")
    let view = MarkdownTextView()
    view.pictures = notes
    view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
    let board = NSPasteboard(name: NSPasteboard.Name("NoteChecks-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let file = root.appendingPathComponent("gatto.png")
    try picture(800, 400).write(to: file)

    view.show("prima")
    board.clearContents()
    board.writeObjects([file as NSURL])
    check(view.insertPictures(from: board) && view.string == "prima\n![gatto](images/gatto.png)\n" && view.shownText == "prima\n\n", "a file is seen as a picture on a line of its own")
    let line = view.layoutManager!.lineFragmentRect(forGlyphAt: view.layoutManager!.glyphIndexForCharacter(at: 8), effectiveRange: nil)
    check(abs(line.height - 208) < 14, "as large as the note is wide \(line.height)")
    view.insertText("dopo", replacementRange: view.selectedRange())
    check(view.string.hasSuffix(".png)\ndopo"), "and the user goes on writing under it")

    board.clearContents()
    board.setData(picture(20, 20), forType: .png)
    view.show("")
    check(view.insertPictures(from: board) && view.string.hasPrefix("![image](images/image-"), "a copied picture can be pasted")
    board.setString("testo", forType: .string)
    check(!view.insertPictures(from: board), "but text is pasted as text")
    board.clearContents()
    let other = root.appendingPathComponent("testo.txt")
    try Data("a".utf8).write(to: other)
    board.writeObjects([other as NSURL])
    check(!view.insertPictures(from: board), "and the other files are left alone")

    view.show("a\n![gatto](images/gatto.png)\nb")
    view.setSelectedRange(NSRange(location: 5, length: 0))
    check(view.selectedRange().location == 28, "the cursor does not enter the text of a picture")
    view.deleteBackward(nil)
    check(view.string == "a\n\nb", "deleting there removes it")
    view.show("![manca](images/non-c-e.png)")
    check(view.shownText == view.string, "a picture that is not there shows its text")
}

@MainActor
func checkPDF() throws {
    let notes = try book("pdf")
    let file = root.appendingPathComponent("grande.png")
    try picture(600, 600).write(to: file)
    let path = notes.addPicture(.file(file))!
    let text = "# Titolo **grasso**\n- [x] fatto\n- [ ] da fare\n\n![foto](\(path))\n" + (1...80).map { "Riga numero \($0)" }.joined(separator: "\n")
    let url = root.appendingPathComponent("nota.pdf")
    try NotePDF.write(text, pictures: notes, to: url)
    let document = PDFDocument(url: url)
    let pages = (0..<(document?.pageCount ?? 0)).map { document!.page(at: $0)!.string ?? "" }
    check(pages.count >= 3 && pages[0].contains("Titolo grasso") && !pages.joined().contains("#") && !pages.joined().contains("**"), "a note becomes a PDF with its look, without marks \(pages.count)")
    check((1...80).allSatisfy { number in pages.contains { $0.contains("Riga numero \(number)\n") || $0.hasSuffix("Riga numero \(number)") } }, "every line is on a page")
    let attributes = document!.documentAttributes ?? [:]
    check(attributes[PDFDocumentAttribute.authorAttribute] == nil && !attributes.values.contains { "\($0)".contains(NSUserName()) || "\($0)".contains(NSFullUserName()) }, "and nothing about the user \(attributes.keys)")
    let page = document!.page(at: 0)!
    let image = page.thumbnail(of: CGSize(width: 300, height: 424), for: .mediaBox)
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    let colors = stride(from: 0, to: bitmap.pixelsHigh, by: 4).map { bitmap.colorAt(x: bitmap.pixelsWide / 2, y: $0)!.usingColorSpace(.sRGB)! }
    check(colors[0].brightnessComponent > 0.95 && colors.contains { $0.redComponent > 0.8 && $0.greenComponent < 0.35 }, "on white paper, with its picture")
}

@MainActor
func checkFilePreviews() throws {
    func pause(_ milliseconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(milliseconds / 1_000)) }
    let folder = root.appendingPathComponent("previews", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func pdf(_ name: String, height: CGFloat, pages: Int) -> URL {
        let url = folder.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 600, height: height)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for _ in 0..<pages { context.beginPDFPage(nil); context.fill(CGRect(x: 50, y: 50, width: 100, height: 100)); context.endPDFPage() }
        context.closePDF()
        return url
    }
    let view = FileContentView(frame: CGRect(x: 0, y: 0, width: 600, height: 440))
    let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    /// How much of the file is above what is seen, from 0 to 1, and how many times the capsule it is tall.
    func state() -> (place: CGFloat, height: CGFloat) {
        let scroll = FileContentView.scrollView(in: view)!, seen = scroll.documentVisibleRect, all = scroll.documentView!.bounds
        let above = scroll.documentView!.isFlipped ? seen.minY - all.minY : all.maxY - seen.maxY
        return (above / max(1, all.height - seen.height), all.height / seen.height)
    }
    func wheel(_ lines: Int32) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!
        FileContentView.scrollView(in: view)!.scrollWheel(with: NSEvent(cgEvent: event)!)
    }

    for (name, url) in [("a very tall page", pdf("alto.pdf", height: 4_000, pages: 1)), ("many pages", pdf("pagine.pdf", height: 800, pages: 6))] {
        view.show(url)
        pause(200)
        check(state().place < 0.02 && state().height > 5, "a PDF with \(name) starts from its top, as wide as the capsule \(state())")
        check(FileContentView.scrollView(in: view)!.documentVisibleRect.width == view.bounds.width, "from one side to the other")
        wheel(-300)
        pause(100)
        check(state().place > 0.02, "it scrolls with the pointer \(state().place)")
        var steps = 0
        while view.scrollPage(isUp: false), steps < 30 { steps += 1; pause(260) }
        check(state().place > 0.98 && steps > 2 && steps < 30, "and with the keys, to its end \(state().place) \(steps)")
        view.scrollPage(isUp: true)
        pause(260)
        check(state().place < 0.98, "and back")
    }
    let tall = folder.appendingPathComponent("alta.png"), wide = folder.appendingPathComponent("larga.png")
    try picture(300, 3_000).write(to: tall)
    try picture(900, 300).write(to: wide)
    view.show(tall)
    pause(400)
    check(state().height > 5 && state().place < 0.02 && view.scrollPage(isUp: false), "a tall picture scrolls too \(state())")
    view.show(wide)
    pause(400)
    check(abs(state().height - 1) < 0.01 && !view.scrollPage(isUp: false), "one that fits is seen whole")
    view.show(folder.appendingPathComponent("testo.txt"))
    check(view.subviews.count == 1 && view.subviews[0] is QLPreviewView, "macOS shows the other files")
    view.clear()
    check(view.subviews.isEmpty, "and nothing is left after")
}

@MainActor
func checkSaving() async throws {
    let notes = try book("saving")
    notes.add("uno")
    let model = NoteEditorModel(note: notes.notes[0], notes: notes, delay: .milliseconds(50))
    let file = notes.url.appendingPathComponent("uno.md")
    model.text = "# Uno\n\ndue"
    check(model.state == .changed && content(file) == "uno\n" && model.title == "Uno", "a change is not saved at each letter")
    try await Task.sleep(for: .milliseconds(200))
    check(model.state == .saved && content(file) == "# Uno\n\ndue", "but a moment later")
    try write("dal telefono", "uno.md", in: notes.url)
    model.readAgain()
    check(model.text == "dal telefono" && model.state == .saved, "what another app wrote is shown when the user comes back")
    model.text = " \n"
    check(model.save() && content(file) == "dal telefono", "a note without words keeps the last ones until it is left")
    model.text = "non si salva"
    try FileManager.default.removeItem(at: notes.url)
    try Data().write(to: notes.url)
    check(!model.save() && model.state == .failed && model.text == "non si salva", "a note that cannot be saved says so, and keeps its text")
    check(!model.leave() && model.state == .leaving, "it is not lost at the first Esc")
    model.text = "non si salva ancora"
    check(!model.leave() && model.leave(), "but the user can leave it")
}

@MainActor
func checkCapsule() throws {
    func settle(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let event = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }
    var capsule: NSPanel? { NSApp.windows.compactMap { $0 as? FloatingCapsulePanel }.first(where: \.isVisible) }
    var writing: MarkdownTextView? { capsule?.firstResponder as? MarkdownTextView }
    var field: NSTextView? { (capsule?.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil } }
    func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "") {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: capsule!.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        NSApp.postEvent(event, atStart: false)
        settle(0.15)
    }
    func search(_ text: String) {
        field!.insertText(text, replacementRange: NSRange(location: 0, length: field!.string.utf16.count))
        settle(0.15)
    }
    /// The black glass, without its shadow, in the coordinates of the screen.
    func glass() -> CGRect {
        let view = capsule!.contentView!
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / view.bounds.width
        var box = CGRect.null
        for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: image.pixelsWide, by: 2) where image.colorAt(x: x, y: y)!.alphaComponent > 0.7 {
                box = box.union(CGRect(x: CGFloat(x) / scale, y: CGFloat(y) / scale, width: 1, height: 1))
            }
        }
        return CGRect(x: capsule!.frame.minX + box.minX, y: capsule!.frame.maxY - box.maxY, width: box.width, height: box.height)
    }
    var copied: [String] = []
    var opened: [URL] = []
    var pointer = CGPoint(x: NSScreen.main!.visibleFrame.midX, y: NSScreen.main!.visibleFrame.midY + 200)
    UserDefaults().removePersistentDomain(forName: "NoteChecks-timers")
    let timers = TimerCenter(defaults: UserDefaults(suiteName: "NoteChecks-timers")!)
    func coordinator(_ notes: NoteBook) -> WebSearchCoordinator {
        WebSearchCoordinator(
            pointerLocation: { pointer }, engine: { .google }, options: { SearchOptions(takesNotes: true) }, size: { 1 }, copy: { copied.append($0) },
            timers: timers, notes: notes, catalog: ApplicationCatalog()
        )
    }
    // Only its keys matter: they must work also when another app is active.
    let menu = NSMenu(), edit = NSMenuItem(), items = NSMenu()
    for (action, key) in [("copy:", "c"), ("selectAll:", "a"), ("undo:", "z")] { items.addItem(NSMenuItem(title: action, action: Selector((action)), keyEquivalent: key)) }
    edit.submenu = items
    menu.addItem(edit)
    NSApp.mainMenu = menu

    // A window opened while the app is starting would bring it to the front.
    settle(0.5)
    let notes = try book("capsule")
    try write("vecchio", "vecchio.md", in: notes.url, minutesAgo: 5)
    let milk = notes.url.appendingPathComponent("comprare il latte.md")
    let find = coordinator(notes)
    func open(_ text: String) { find.toggle { opened.append($0) }; settle(0.3); search(text) }

    open("\"comprare il latte"); press(36)
    check(capsule == nil && files(notes.url) == ["comprare il latte.md: comprare il latte\n", "vecchio.md: vecchio"], "Return saves the note and closes the capsule")
    open("\""); press(36, .command)
    check(capsule == nil && copied == ["comprare il latte"], "Command-Return on a note copies it")
    open("\""); press(51, .command)
    check(capsule != nil && files(notes.url) == ["vecchio.md: vecchio"], "Command-Delete removes the chosen note")
    press(125); press(36)
    check(capsule != nil && files(notes.url).count == 2, "Return on the removed note puts it back")

    let window = capsule!, small = glass()
    press(125); press(36); settle(0.3)
    let large = glass()
    check(capsule === window && writing?.string == "vecchio", "Return on a note opens it in the same capsule, ready for writing")
    check(abs(small.width - 340) < 4 && abs(large.width - 620) < 4 && abs(large.height - 500) < 4 && abs(large.midX - small.midX) < 3 && abs(large.maxY - small.maxY) < 3, "which becomes larger around the same place \(small) \(large)")
    check(NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid() && window.isKeyWindow, "without leaving the app in use")
    press(36, .command, "\r"); press(51, .command, "\u{7F}")
    check(copied.count == 1 && files(notes.url).count == 2 && writing != nil, "the keys that copy and remove are only for the list")
    writing!.insertText("vecchio, cambiato", replacementRange: NSRange(location: 0, length: writing!.string.utf16.count))
    press(53)
    check(content(notes.url.appendingPathComponent("vecchio.md")) == "vecchio, cambiato", "Esc saves what was just written")
    check(capsule === window && field?.string == "\"" && field?.selectedRange() == NSRange(location: 1, length: 0), "and goes back to the list, with the same search")
    let again = glass()
    check(abs(again.width - small.width) < 3 && abs(again.midX - small.midX) < 3 && abs(again.maxY - small.maxY) < 3, "in the capsule as it was \(again)")
    press(36, .command)
    check(copied.last == "vecchio, cambiato", "where the same note is still chosen")

    open("\"comprare"); press(125); press(36); settle(0.3)
    writing!.insertText("- pane", replacementRange: writing!.selectedRange()); press(36, [], "\r")
    writing!.insertText("uova", replacementRange: writing!.selectedRange()); settle(0.9)
    check(content(milk) == "comprare il latte\n- pane\n- uova", "it is saved while the user writes, and Return goes on with a list")
    press(0, .command, "a")
    check(writing!.selectedRange().length == writing!.string.utf16.count, "Command-A chooses all the text")
    press(6, .command, "z")
    check(writing!.string != "comprare il latte\n- pane\n- uova", "Command-Z goes back")
    writing!.insertText("# Fine", replacementRange: NSRange(location: 0, length: writing!.string.utf16.count))
    let other = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 80, height: 60), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    other.isReleasedWhenClosed = false
    other.makeKeyAndOrderFront(nil); settle(0.2)
    check(writing == nil || !writing!.window!.isKeyWindow, "another window can take the keyboard")
    check(NSApp.windows.contains { ($0 as? FloatingCapsulePanel)?.isVisible == true }, "an open note stays there while the user is in another window")
    find.toggle { _ in }; settle(0.2)
    check(writing?.string == "# Fine" && writing?.window?.isKeyWindow == true, "the hotkey brings the keyboard back to it")
    other.orderOut(nil)
    find.toggle { _ in }; settle(0.2)
    check(capsule == nil && content(milk) == "# Fine", "and pressed there it closes everything, and saves")

    open("\"fine"); press(125); press(36); settle(0.3)
    writing!.insertText("", replacementRange: NSRange(location: 0, length: writing!.string.utf16.count)); press(53)
    check(capsule != nil && !FileManager.default.fileExists(atPath: milk.path) && notes.lastRemoved?.text == "# Fine", "a note left without words goes away, and can come back")
    press(53)
    check(capsule == nil, "a second Esc closes the capsule")

    // In a corner there is less room around the capsule.
    let area = NSScreen.main!.visibleFrame
    for corner in [CGPoint(x: area.maxX - 5, y: area.minY + 5), CGPoint(x: area.minX + 5, y: area.maxY - 5)] {
        pointer = corner
        open("\""); let before = glass()
        press(36); settle(0.3); let after = glass()
        press(53); let back = glass()
        check(area.insetBy(dx: -1, dy: -1).contains(after) && abs(after.width - 620) < 4 && abs(back.minX - before.minX) < 3 && abs(back.maxY - before.maxY) < 3, "near an edge the whole note is on the screen, and the capsule goes back to its place")
        find.close(); settle(0.1)
    }
    open("\""); press(126); press(36)
    check(capsule == nil && opened == [notes.url], "the last row opens the folder")

    pointer = CGPoint(x: area.midX, y: area.midY + 200)
    open("\"chiamare Anna tra 20 minuti"); press(36)
    let call = notes.url.appendingPathComponent("chiamare Anna tra 20 minuti.md")
    check(capsule == nil && FileManager.default.fileExists(atPath: call.path) && timers.timers.map(\.name) == ["chiamare Anna"] && timers.timers[0].note == call.lastPathComponent, "Return saves the note and its reminder")
    check(abs(timers.timers[0].end.timeIntervalSinceNow - 1_200) < 5 && timers.timers.countdowns.isEmpty, "for the time that was written")
    open("\""); press(51, .command)
    check(timers.timers.isEmpty && !FileManager.default.fileExists(atPath: call.path), "removing the note removes the reminder")
    press(126); press(126); press(36)
    check(timers.timers.map(\.name) == ["chiamare Anna"] && FileManager.default.fileExists(atPath: call.path), "and they come back together")
    find.close()

    // The guide and the preview of the files.
    let home = root.appendingPathComponent("home", isDirectory: true)
    for name in ["gatto uno.txt", "gatto due.txt"] { try write("ciao", name, in: home) }
    var settings = 0
    var options = SearchOptions(takesNotes: true)
    let files = WebSearchCoordinator(
        pointerLocation: { pointer }, engine: { .google }, options: { options }, size: { 1 }, copy: { _ in },
        timers: timers, notes: notes, catalog: ApplicationCatalog(), files: FileIndex(home: home)
    )
    files.openSettings = { settings += 1 }
    opened = []
    func openFiles(_ text: String) { files.toggle { opened.append($0) }; settle(0.3); search(text) }
    openFiles("?"); press(125); press(36)
    check(field?.string == "\"" && field?.selectedRange().location == 1, "Return in the guide writes the mark, ready to go on")
    search("?"); press(126); press(36)
    check(capsule == nil && settings == 1, "or opens Settings for what is off")
    options.findsFiles = true
    openFiles("!gatto"); settle(1)
    let list = glass()
    press(36); settle(0.6)
    check(abs(glass().width - 620) < 4 && field == nil && opened.isEmpty, "Return shows the file in the capsule, which becomes larger")
    press(36); settle(0.2)
    check(capsule != nil && field == nil && opened.isEmpty, "a second Return does not open it by mistake")
    press(125); press(53); settle(0.3)
    check(abs(glass().width - list.width) < 4 && field?.string == "!gatto", "Esc goes back to the list")
    press(36); settle(0.4); press(37, .command, "l")
    check(capsule == nil && opened.count == 1 && opened[0].lastPathComponent.hasPrefix("gatto"), "Command-L opens the file that is seen in its app")
    options.openFileHotKey = ShortcutHotKey(keyCode: 35, modifiers: [.command, .option], keyLabel: "P")
    openFiles("!gatto"); settle(1)
    press(37, .command, "l")
    check(field?.string == "!gatto" && opened.count == 1, "with another hotkey, Command-L does nothing")
    press(35, [.command, .option], "p")
    check(capsule == nil && opened.count == 2, "and the chosen one opens the file, also from the list")

    let locked = coordinator(NoteBook(support: root.appendingPathComponent("locked"), defaults: UserDefaults(suiteName: "NoteChecks-locked")!))
    locked.toggle { _ in }; settle(0.3); search("\"importante"); press(36)
    check(field?.string == "\"importante", "a note that cannot be saved stays in the capsule")
    locked.close()
}

@main
@MainActor
enum NoteChecks {
    static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        UserDefaults.standard.set("it", forKey: AppLanguage.key)
        defer {
            UserDefaults.standard.removeObject(forKey: AppLanguage.key)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appendingPathComponent("locked").path)
            try? FileManager.default.removeItem(at: root)
        }
        if CommandLine.arguments.contains("--windows") {
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApp.finishLaunching()
            try FileManager.default.createDirectory(at: root.appendingPathComponent("locked"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
            UserDefaults.standard.set(false, forKey: Motion.key)
            defer { UserDefaults.standard.removeObject(forKey: Motion.key) }
            try checkCapsule()
        } else {
            checkRequests()
            checkTitles()
            checkMarkdown()
            try checkFolder()
            try checkPictures()
            try checkBook()
            try checkOldNotes()
            checkStyles()
            try checkEditorPictures()
            try checkPDF()
            try checkFilePreviews()
            try await checkSaving()
            checkSearch()
        }
    }
}
