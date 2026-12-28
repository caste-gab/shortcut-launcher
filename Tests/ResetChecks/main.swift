import AppKit
import ShortcutCore

// The app goes back to when it was installed. Everything happens in folders and settings made for this check.

nonisolated(unsafe) var failures = 0
func check(_ condition: Bool, _ message: String) {
    print("\(condition ? "PASS" : "FAIL"): \(message)")
    if !condition { failures += 1 }
}

@MainActor
func checkReset() throws {
    let files = FileManager.default, root = files.temporaryDirectory.appendingPathComponent("ResetChecks-\(UUID().uuidString)", isDirectory: true)
    let support = root.appendingPathComponent("ShortcutLauncherV2", isDirectory: true), trash = root.appendingPathComponent("Trash", isDirectory: true)
    let library = root.appendingPathComponent("Library", isDirectory: true), mine = root.appendingPathComponent("My notes", isDirectory: true)
    let domain = "prova.reset.checks", defaults = UserDefaults(suiteName: domain)!, other = UserDefaults(suiteName: domain + ".other")!
    defer {
        try? files.removeItem(at: root)
        for name in [domain, domain + ".other"] { UserDefaults.standard.removePersistentDomain(forName: name) }
    }
    try files.createDirectory(at: trash, withIntermediateDirectories: true)
    func toTrash(_ url: URL) throws { try files.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent)) }
    func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }

    // Somebody who has used the app for a while.
    let store = try ShortcutStore(fileURL: support.appendingPathComponent("shortcuts.json"))
    try store.create(name: "Mine", action: .searchWeb, hotKey: ShortcutHotKey(keyCode: 49, modifiers: .option, keyLabel: " "))
    _ = NoteBook(support: support, defaults: defaults).add("Buy milk")
    IntroductionPreference.finish(in: defaults)
    defaults.set(true, forKey: SearchOptions.filesKey)
    defaults.set(Date(), forKey: "updateLastCheck")
    other.set("stays", forKey: "value")
    for folder in ["Caches", "HTTPStorages", "WebKit"] {
        for name in [domain, domain + ".other"] { try files.createDirectory(at: library.appendingPathComponent("\(folder)/\(name)"), withIntermediateDirectories: true) }
    }
    try files.createDirectory(at: mine, withIntermediateDirectories: true)
    try Data("Mine".utf8).write(to: mine.appendingPathComponent("Mine.md"))

    // The Trash does not take it.
    let reset = AppReset(support: support, defaults: defaults, domain: domain, library: library, trash: { _ in throw CocoaError(.fileWriteNoPermission) })
    check((try? reset.removeFiles()) == nil && exists(support) && defaults.bool(forKey: SearchOptions.filesKey), "If the files cannot go to the Trash, nothing changes")

    let real = AppReset(support: support, defaults: defaults, domain: domain, library: library, trash: toTrash)
    try real.removeFiles()
    check(!exists(support), "The folder of the app is gone")
    let saved = try ShortcutStore(fileURL: trash.appendingPathComponent("ShortcutLauncherV2/shortcuts.json"))
    let notes = try files.contentsOfDirectory(atPath: trash.appendingPathComponent("ShortcutLauncherV2/Notes").path)
    check(saved.shortcuts.map(\.name) == ["Mine"] && notes.count == 1, "Shortcuts and notes are in the Trash, and can be taken back")
    real.removeSettings()
    check(defaults.persistentDomain(forName: domain)?.isEmpty ?? true, "No setting is left")
    check(["Caches", "HTTPStorages", "WebKit"].allSatisfy { !exists(library.appendingPathComponent("\($0)/\(domain)")) }, "Nor what macOS keeps for the app")
    check(other.string(forKey: "value") == "stays" && exists(library.appendingPathComponent("Caches/\(domain).other")), "The other apps keep theirs")
    check(exists(mine.appendingPathComponent("Mine.md")), "And the user keeps the notes in a folder of their own")
    check(IntroductionPreference.isNeeded(in: defaults, hasBeenUsed: exists(support.appendingPathComponent("shortcuts.json")) || defaults.object(forKey: "updateLastCheck") != nil), "The next time there is the introduction")
    try real.removeFiles()
    real.removeSettings()
    check(true, "Done again, with nothing to remove, it does not fail")
}

@main
@MainActor
enum ResetChecks {
    static func main() {
        do { try checkReset() } catch { check(false, "\(error)") }
        print(failures == 0 ? "All reset checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
