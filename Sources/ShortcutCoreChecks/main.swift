import Foundation
import ShortcutCore

let abandonedCommandArgument = "--abandoned-command"
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == abandonedCommandArgument {
    let marker = CommandLine.arguments[2]
    _ = try TerminalCommandRunner().run("trap > '\(marker).tmp'; mv '\(marker).tmp' '\(marker)'; sleep 1")
    exit(0)
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func expectError(_ operation: () throws -> Void, _ message: String) {
    do {
        try operation()
        fatalError("FAIL: \(message)")
    } catch {
        print("PASS: \(message)")
    }
}

/// Interrupts once the command has created `marker`, so slow login shells cannot make the check flaky.
func interrupt(_ interruption: TerminalCommandInterruption, onceExists marker: URL) {
    Thread.detachNewThread {
        while !FileManager.default.fileExists(atPath: marker.path) { usleep(10_000) }
        interruption.interrupt(forceAfter: 0.5)
    }
}

func processDisappears(_ processID: Int32, within seconds: TimeInterval) -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    while ProcessInfo.processInfo.systemUptime < deadline {
        if kill(processID, 0) == -1 && errno == ESRCH { return true }
        usleep(20_000)
    }
    return false
}

let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
let storeURL = directory.appendingPathComponent("shortcuts.json")
defer { try? FileManager.default.removeItem(at: directory) }

let applicationURL = directory.appendingPathComponent("Test.app", isDirectory: true)
let applicationContentsURL = applicationURL.appendingPathComponent("Contents", isDirectory: true)
try FileManager.default.createDirectory(at: applicationContentsURL, withIntermediateDirectories: true)
let applicationInfo: [String: String] = [
    "CFBundleIdentifier": "com.example.Test",
    "CFBundlePackageType": "APPL",
    "CFBundleVersion": "1",
    "CFBundleExecutable": "Test"
]
let applicationInfoData = try PropertyListSerialization.data(
    fromPropertyList: applicationInfo,
    format: .xml,
    options: 0
)
try applicationInfoData.write(to: applicationContentsURL.appendingPathComponent("Info.plist"))
let localFileURL = directory.appendingPathComponent("Notes.txt")
try Data("notes".utf8).write(to: localFileURL)
let localFolderURL = directory.appendingPathComponent("Archive", isDirectory: true)
try FileManager.default.createDirectory(at: localFolderURL, withIntermediateDirectories: true)

let legacyApplicationJSON = """
{
  "id": "00000000-0000-0000-0000-000000000001",
  "name": "Legacy app",
  "action": {"type": "openApplication", "value": "\(applicationURL.path)"},
  "hotKey": {"keyCode": 13, "modifiers": 1, "keyLabel": "R"}
}
"""
let legacyWebsiteJSON = """
{
  "id": "00000000-0000-0000-0000-000000000002",
  "name": "Legacy website",
  "action": {"type": "openWebsite", "value": "https://legacy.example"},
  "hotKey": {"keyCode": 14, "modifiers": 1, "keyLabel": "E"}
}
"""
let legacyApplication = try JSONDecoder().decode(
    ShortcutDefinition.self,
    from: Data(legacyApplicationJSON.utf8)
)
let legacyWebsite = try JSONDecoder().decode(
    ShortcutDefinition.self,
    from: Data(legacyWebsiteJSON.utf8)
)
check(
    legacyApplication.action == .openApplication(path: applicationURL.path),
    "literal legacy application JSON still decodes"
)
check(
    legacyWebsite.action == .openWebsite(url: "https://legacy.example"),
    "literal legacy website JSON still decodes"
)
let defaultBrowserAction = try JSONDecoder().decode(
    ShortcutAction.self,
    from: Data(#"{"type":"openDefaultBrowser"}"#.utf8)
)
let encodedDefaultBrowserAction = try JSONSerialization.jsonObject(
    with: JSONEncoder().encode(defaultBrowserAction)
) as? [String: String]
check(
    encodedDefaultBrowserAction == ["type": "openDefaultBrowser"],
    "default browser action persists without a value"
)
let searchWebAction = try JSONDecoder().decode(
    ShortcutAction.self,
    from: Data(#"{"type":"searchWeb"}"#.utf8)
)
let encodedSearchWebAction = try JSONSerialization.jsonObject(
    with: JSONEncoder().encode(searchWebAction)
) as? [String: String]
check(
    searchWebAction == .searchWeb && encodedSearchWebAction == ["type": "searchWeb"],
    "web search action persists without a value"
)
do {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("SearchWebChecks-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try ShortcutStore(fileURL: folder.appendingPathComponent("shortcuts.json"))
    try store.create(
        name: "Cerca",
        action: .searchWeb,
        hotKey: ShortcutHotKey(keyCode: 5, modifiers: .command)
    )
    let copy = try ShortcutStore(fileURL: folder.appendingPathComponent("copy.json"))
    try copy.importShortcuts(from: store.exportData())
    check(
        copy.shortcuts.map(\.action) == [.searchWeb] && !copy.shortcuts[0].matches(searchTerm: "google"),
        "a web search shortcut can be saved, exported, and imported"
    )
}
let defaultBrowserShortcut = ShortcutDefinition(
    name: "Open browser",
    action: defaultBrowserAction,
    hotKey: ShortcutHotKey(keyCode: 15, modifiers: .command)
)
check(
    defaultBrowserShortcut.matches(searchTerm: "browser")
        && !defaultBrowserShortcut.matches(searchTerm: "https"),
    "default browser shortcut search matches only its name"
)
let defaultBrowserStoreURL = directory.appendingPathComponent("default-browser.json")
let defaultBrowserStore = try ShortcutStore(fileURL: defaultBrowserStoreURL)
let storedDefaultBrowser = try defaultBrowserStore.create(
    name: "Open browser",
    action: defaultBrowserAction,
    hotKey: ShortcutHotKey(keyCode: 16, modifiers: .command)
)
let reopenedDefaultBrowserStore = try ShortcutStore(fileURL: defaultBrowserStoreURL)
check(
    reopenedDefaultBrowserStore.shortcuts == [storedDefaultBrowser],
    "default browser shortcut persists and reopens without a target"
)

let conversionAction = try JSONDecoder().decode(
    ShortcutAction.self,
    from: Data(#"{"type":"convertFile"}"#.utf8)
)
check(conversionAction == .convertFile, "conversion action decodes without a target path")
let encodedConversionAction = try JSONSerialization.jsonObject(
    with: JSONEncoder().encode(conversionAction)
) as? [String: String]
check(
    encodedConversionAction == ["type": "convertFile"],
    "conversion action persists without a target path"
)
let musicAction = try JSONDecoder().decode(ShortcutAction.self, from: Data(#"{"type":"controlMusic"}"#.utf8))
let encodedMusicAction = try JSONSerialization.jsonObject(with: JSONEncoder().encode(musicAction)) as? [String: String]
check(musicAction == .controlMusic && encodedMusicAction == ["type": "controlMusic"], "the music action is saved without a target")
let legacyConversionAction = try JSONDecoder().decode(
    ShortcutAction.self,
    from: Data(#"{"type":"convertFile","value":"/tmp/old.png"}"#.utf8)
)
check(
    legacyConversionAction == .convertFile,
    "legacy conversion payload decodes without keeping a file path"
)
let conversionShortcut = ShortcutDefinition(
    name: "Convert file",
    action: conversionAction,
    hotKey: ShortcutHotKey(keyCode: 17, modifiers: .command)
)
check(conversionShortcut.matches(searchTerm: "CONVERT"), "conversion shortcut search matches its name")
check(
    !conversionShortcut.matches(searchTerm: "old.png"),
    "conversion shortcut search ignores any file path"
)
let conversionStoreURL = directory.appendingPathComponent("conversion.json")
let conversionStore = try ShortcutStore(fileURL: conversionStoreURL)
let storedConversion = try conversionStore.create(
    name: "Convert file",
    action: conversionAction,
    hotKey: ShortcutHotKey(keyCode: 18, modifiers: .command)
)
let reopenedConversionStore = try ShortcutStore(fileURL: conversionStoreURL)
check(
    reopenedConversionStore.shortcuts == [storedConversion],
    "conversion shortcut persists and reopens without a target file"
)

let store = try ShortcutStore(fileURL: storeURL)
let firstHotKey = ShortcutHotKey(keyCode: 13, modifiers: .command)
let created = try store.create(
    name: "Research",
    action: .openWebsite(url: "https://example.com"),
    hotKey: firstHotKey
)
let reopenedWebsiteStore = try ShortcutStore(fileURL: storeURL)
check(reopenedWebsiteStore.shortcuts == [created], "existing website action tags still decode")
let edited = ShortcutDefinition(
    id: created.id,
    name: "Notes",
    action: .openApplication(path: applicationURL.path),
    hotKey: ShortcutHotKey(keyCode: 45, modifiers: [.command, .option])
)
try store.update(edited)
let reopenedStore = try ShortcutStore(fileURL: storeURL)
check(reopenedStore.shortcuts == [edited], "create and edit persist")
check(edited.matches(searchTerm: "NOTES"), "search matches names without case sensitivity")
check(edited.matches(searchTerm: "  notes \n"), "search trims surrounding query whitespace")
check(created.matches(searchTerm: "EXAMPLE.COM"), "search matches website targets without case sensitivity")
check(edited.matches(searchTerm: "TEST.APP"), "search matches application targets")
check(edited.matches(searchTerm: "   "), "blank search matches every shortcut")
check(!edited.matches(searchTerm: "missing"), "search excludes non-matches")

let additionalActionsURL = directory.appendingPathComponent("additional-actions.json")
let additionalActionsStore = try ShortcutStore(fileURL: additionalActionsURL)
let fileShortcut = try additionalActionsStore.create(
    name: "Notes file",
    action: .openItem(path: localFileURL.path),
    hotKey: ShortcutHotKey(keyCode: 31, modifiers: .command)
)
let folderShortcut = try additionalActionsStore.create(
    name: "Archive folder",
    action: .openItem(path: localFolderURL.path),
    hotKey: ShortcutHotKey(keyCode: 32, modifiers: .command)
)
let reopenedAdditionalActions = try ShortcutStore(fileURL: additionalActionsURL)
check(
    reopenedAdditionalActions.shortcuts == [fileShortcut, folderShortcut],
    "file and folder actions persist without altering their values"
)
check(fileShortcut.matches(searchTerm: "NOTES.TXT"), "search matches file targets")
check(folderShortcut.matches(searchTerm: "archive"), "search matches folder targets")

let deletionStoreURL = directory.appendingPathComponent("deletion.json")
let deletionStore = try ShortcutStore(fileURL: deletionStoreURL)
let removed = try deletionStore.create(
    name: "Remove",
    action: .openWebsite(url: "https://example.com"),
    hotKey: firstHotKey
)
let kept = try deletionStore.create(
    name: "Keep",
    action: .openWebsite(url: "https://example.org"),
    hotKey: ShortcutHotKey(keyCode: 45, modifiers: [.command, .option])
)
try deletionStore.delete(id: removed.id)
let reopenedDeletionStore = try ShortcutStore(fileURL: deletionStoreURL)
check(reopenedDeletionStore.shortcuts == [kept], "delete persists and preserves other shortcuts")
expectError({
    try deletionStore.delete(id: removed.id)
}, "deleting a missing shortcut is rejected")
check(deletionStore.shortcuts == [kept], "failed delete leaves the in-memory list unchanged")

try deletionStore.restore(removed, at: 0)
check(
    deletionStore.shortcuts == [removed, kept] && (try? ShortcutStore(fileURL: deletionStoreURL))?.shortcuts == [removed, kept],
    "a deleted shortcut comes back in its place, and is saved"
)
expectError({ try deletionStore.restore(removed, at: 0) }, "a shortcut that is there cannot come back twice")
try deletionStore.delete(id: removed.id)
let replacement = try deletionStore.create(
    name: "Same keys",
    action: .openWebsite(url: "https://example.net"),
    hotKey: removed.hotKey
)
expectError({ try deletionStore.restore(removed, at: 0) }, "nor when its hotkey has gone to another one")
check(deletionStore.shortcuts == [kept, replacement], "a refused return changes nothing")
let gone = ShortcutDefinition(
    name: "Gone",
    action: .openItem(path: directory.appendingPathComponent("gone.txt").path),
    hotKey: ShortcutHotKey(keyCode: 46, modifiers: .option)
)
try deletionStore.restore(gone, at: 99)
check(deletionStore.shortcuts.last == gone, "it comes back also when its file is gone or the list has become shorter")

try deletionStore.reorder([gone.id, kept.id, replacement.id])
check(
    deletionStore.shortcuts == [gone, kept, replacement]
        && (try? ShortcutStore(fileURL: deletionStoreURL))?.shortcuts == [gone, kept, replacement],
    "the shortcuts keep the order chosen by the user"
)
try deletionStore.reorder([replacement.id, UUID(), replacement.id])
check(
    deletionStore.shortcuts == [replacement, gone, kept],
    "an order that does not name every shortcut never loses one"
)

let failedDeletionDirectory = directory.appendingPathComponent("failed-deletion", isDirectory: true)
let failedDeletionStore = try ShortcutStore(
    fileURL: failedDeletionDirectory.appendingPathComponent("shortcuts.json")
)
let failedDeletion = try failedDeletionStore.create(
    name: "Keep on write failure",
    action: .openWebsite(url: "https://example.net"),
    hotKey: ShortcutHotKey(keyCode: 39, modifiers: [.command, .option])
)
try FileManager.default.removeItem(at: failedDeletionDirectory)
try Data("not a directory".utf8).write(to: failedDeletionDirectory)
expectError({
    try failedDeletionStore.delete(id: failedDeletion.id)
}, "delete reports persistence failures")
check(
    failedDeletionStore.shortcuts == [failedDeletion],
    "failed delete write leaves the in-memory list unchanged"
)

let invalidStoreURL = directory.appendingPathComponent("invalid.json")
let invalidStore = try ShortcutStore(fileURL: invalidStoreURL)
expectError({
    try invalidStore.create(
        name: "Broken",
        action: .openWebsite(url: "not a URL"),
        hotKey: firstHotKey
    )
}, "invalid website is rejected")
let incompleteApplicationURL = directory.appendingPathComponent("NotAnApplication.app")
try FileManager.default.createDirectory(at: incompleteApplicationURL, withIntermediateDirectories: true)
expectError({
    try invalidStore.create(
        name: "Invalid bundle",
        action: .openApplication(path: incompleteApplicationURL.path),
        hotKey: firstHotKey
    )
}, "invalid application bundle is rejected")
expectError({
    try invalidStore.create(
        name: "Document",
        action: .openApplication(path: "/tmp/Document.pdf"),
        hotKey: firstHotKey
    )
}, "non-application file is rejected")
check(invalidStore.shortcuts.isEmpty, "invalid shortcut does not enter the store")
expectError({
    try invalidStore.create(
        name: "Missing file",
        action: .openItem(path: directory.appendingPathComponent("Missing.txt").path),
        hotKey: firstHotKey
    )
}, "missing file or folder is rejected")
expectError({
    try invalidStore.create(
        name: "Relative file",
        action: .openItem(path: "Notes.txt"),
        hotKey: firstHotKey
    )
}, "relative file or folder path is rejected")
check(invalidStore.shortcuts.isEmpty, "invalid new actions do not enter the store")

let duplicateStoreURL = directory.appendingPathComponent("duplicates.json")
let duplicateStore = try ShortcutStore(fileURL: duplicateStoreURL)
try duplicateStore.create(
    name: "First",
    action: .openWebsite(url: "https://example.com"),
    hotKey: firstHotKey
)
expectError({
    try duplicateStore.create(
        name: "Second",
        action: .openWebsite(url: "https://example.org"),
        hotKey: firstHotKey
    )
}, "duplicate hotkeys are rejected")
expectError({
    try duplicateStore.create(
        name: "Same chord, different label",
        action: .openWebsite(url: "https://example.net"),
        hotKey: ShortcutHotKey(keyCode: firstHotKey.keyCode, modifiers: firstHotKey.modifiers, keyLabel: "P")
    )
}, "duplicate hotkeys are rejected even when their display labels differ")

var openedURLs: [URL] = []
let runner = ShortcutRunner { url in
    openedURLs.append(url)
    return true
}
var legacyOpenedURLs: [URL] = []
let legacyRunner = ShortcutRunner(openURL: { url in
    legacyOpenedURLs.append(url)
    return true
})
try legacyRunner.run(legacyApplication.action)
check(
    legacyOpenedURLs.last == applicationURL,
    "runner executes a literal legacy application action"
)
try legacyRunner.run(legacyWebsite.action)
check(
    legacyOpenedURLs.last?.absoluteString == "https://legacy.example",
    "runner executes a literal legacy website action"
)
try runner.run(.openWebsite(url: "https://example.com/path"))
check(
    openedURLs.map(\.absoluteString) == ["https://example.com/path"],
    "runner forwards the website URL to macOS"
)
try runner.run(.openWebsite(url: "www.google.com"))
check(
    openedURLs.last?.absoluteString == "https://www.google.com",
    "website without a scheme opens over HTTPS"
)
try runner.run(.openApplication(path: applicationURL.path))
check(openedURLs.last == applicationURL, "runner forwards an application URL to macOS")
try runner.run(.openItem(path: localFileURL.path))
check(openedURLs.last == localFileURL, "runner forwards a file URL to macOS")
try runner.run(.openItem(path: localFolderURL.path))
check(openedURLs.last == localFolderURL, "runner forwards a folder URL to macOS")
let openedCountBeforeConversion = openedURLs.count
var conversionRunnerRejected = false
do {
    try runner.run(.convertFile)
} catch ShortcutError.invalidAction {
    conversionRunnerRejected = true
}
check(
    conversionRunnerRejected && openedURLs.count == openedCountBeforeConversion,
    "runner leaves conversion actions for the application UI"
)
var defaultBrowserLaunchCount = 0
var defaultBrowserURLOpenCount = 0
let defaultBrowserRunner = ShortcutRunner(
    openURL: { _ in
        defaultBrowserURLOpenCount += 1
        return false
    },
    openDefaultBrowser: {
        defaultBrowserLaunchCount += 1
        return true
    }
)
try defaultBrowserRunner.run(defaultBrowserAction)
check(
    defaultBrowserLaunchCount == 1 && defaultBrowserURLOpenCount == 0,
    "runner invokes the default browser callback without opening a URL"
)
let failingDefaultBrowserRunner = ShortcutRunner(
    openURL: { _ in true },
    openDefaultBrowser: { false }
)
var defaultBrowserFailureWasReported = false
do {
    try failingDefaultBrowserRunner.run(defaultBrowserAction)
} catch ShortcutError.couldNotOpen {
    defaultBrowserFailureWasReported = true
}
check(
    defaultBrowserFailureWasReported,
    "runner reports when the default browser callback fails"
)
let displayHotKey = ShortcutHotKey(
    keyCode: 13,
    modifiers: [.command, .option],
    keyLabel: "W"
)
check(displayHotKey.displayText == "⌘ ⌥ W", "hotkeys have a readable macOS label")
check(
    ShortcutHotKey(keyCode: 13, modifiers: .command, keyLabel: "K")
        == ShortcutHotKey(keyCode: 13, modifiers: .command, keyLabel: "P"),
    "hotkey equality represents the registered chord, not its display label"
)

let terminalCommand = "printf 'Hello V2'"
let terminalAction = try JSONDecoder().decode(
    ShortcutAction.self,
    from: Data(#"{"type":"runTerminalCommand","value":"printf 'Hello V2'"}"#.utf8)
)
check(
    terminalAction == .runTerminalCommand(command: terminalCommand),
    "terminal command JSON decodes with its saved command"
)
let encodedTerminalAction = try JSONSerialization.jsonObject(
    with: JSONEncoder().encode(terminalAction)
) as? [String: String]
check(
    encodedTerminalAction == ["type": "runTerminalCommand", "value": terminalCommand],
    "terminal command JSON preserves its command"
)
let terminalShortcut = ShortcutDefinition(
    name: "Print greeting",
    action: terminalAction,
    hotKey: ShortcutHotKey(keyCode: 21, modifiers: .command)
)
check(
    terminalShortcut.matches(searchTerm: "hello v2"),
    "terminal shortcut search matches command text"
)
let terminalStoreURL = directory.appendingPathComponent("terminal.json")
let terminalStore = try ShortcutStore(fileURL: terminalStoreURL)
let storedTerminalShortcut = try terminalStore.create(
    name: "Print greeting",
    action: terminalAction,
    hotKey: ShortcutHotKey(keyCode: 22, modifiers: .command)
)
let reopenedTerminalStore = try ShortcutStore(fileURL: terminalStoreURL)
check(
    reopenedTerminalStore.shortcuts == [storedTerminalShortcut],
    "terminal command persists and reopens"
)
let emptyTerminalStoreURL = directory.appendingPathComponent("empty-terminal-prompt.json")
let emptyTerminalStore = try ShortcutStore(fileURL: emptyTerminalStoreURL)
var emptyTerminalShortcut: ShortcutDefinition?
do {
    emptyTerminalShortcut = try emptyTerminalStore.create(
        name: "Terminal prompt",
        action: .runTerminalCommand(command: ""),
        hotKey: ShortcutHotKey(keyCode: 23, modifiers: .command)
    )
} catch {}
let reopenedEmptyTerminalStore = try ShortcutStore(fileURL: emptyTerminalStoreURL)
if let emptyTerminalShortcut {
    check(
        emptyTerminalShortcut.action == .runTerminalCommand(command: "")
            && reopenedEmptyTerminalStore.shortcuts == [emptyTerminalShortcut],
        "empty terminal prompt draft persists and reopens"
    )
} else {
    check(false, "empty terminal prompt draft persists and reopens")
}
let savedReturnHotKey = try JSONDecoder().decode(
    ShortcutHotKey.self,
    from: Data(#"{"modifiers":15,"keyLabel":"\r","keyCode":36}"#.utf8)
)
check(savedReturnHotKey.displayText == "⌘ ⌥ ⌃ ⇧ ↩", "a saved Return hotkey shows its symbol")
let specialKeys: [(keyCode: UInt16, recordedLabel: String, expected: String)] = [
    (76, "\u{3}", "⌤"), (48, "\t", "⇥"), (48, "\u{19}", "⇥"), (49, " ", "Spazio"),
    (51, "\u{7F}", "⌫"), (117, "\u{F728}", "⌦"), (53, "\u{1B}", "⎋"),
    (123, "\u{F702}", "←"), (124, "\u{F703}", "→"), (125, "\u{F701}", "↓"), (126, "\u{F700}", "↑"),
    (115, "\u{F729}", "↖"), (119, "\u{F72B}", "↘"), (116, "\u{F72C}", "⇞"), (121, "\u{F72D}", "⇟"),
    (122, "\u{F704}", "F1"), (111, "\u{F70F}", "F12"), (90, "\u{F717}", "F20")
]
for key in specialKeys {
    let hotKey = ShortcutHotKey(keyCode: key.keyCode, modifiers: .command, keyLabel: key.recordedLabel)
    check(hotKey.displayText == "⌘ \(key.expected)", "key \(key.keyCode) is shown as \(key.expected)")
}
check(
    ShortcutHotKey(keyCode: 35, modifiers: .command, keyLabel: "P").displayText == "⌘ P"
        && ShortcutHotKey(keyCode: 41, modifiers: .command, keyLabel: "Ò").displayText == "⌘ Ò",
    "printable keys keep the label of the user's keyboard layout"
)
check(
    ShortcutHotKey(keyCode: 200, modifiers: .command, keyLabel: "\u{F739}").displayText == "⌘ Tasto 200",
    "an unknown key without a visible label shows its code"
)
let terminalRunner = TerminalCommandRunner()
var blankCommandWasRejected = false
do {
    _ = try terminalRunner.run(" \n\t")
} catch {
    blankCommandWasRejected = true
}
check(blankCommandWasRejected, "runner rejects a blank command at invocation")
let backgroundCommandStartedAt = ProcessInfo.processInfo.systemUptime
let backgroundCommandResult = try terminalRunner.run(
    "(printf 'background-stderr' >&2; sleep 1) & sleep 0.05; printf 'shell-stdout'"
)
check(
    backgroundCommandResult.exitCode == 0
        && backgroundCommandResult.standardOutput == "shell-stdout"
        && backgroundCommandResult.standardError == "background-stderr"
        && ProcessInfo.processInfo.systemUptime - backgroundCommandStartedAt < 0.75,
    "runner captures output before shell exit without waiting for background children"
)
let terminalResult = try terminalRunner.run(
    "printf 'stdout'; printf 'stderr' >&2; exit 7"
)
check(
    terminalResult.standardOutput == "stdout"
        && terminalResult.standardError == "stderr"
        && terminalResult.exitCode == 7
        && !terminalResult.outputWasTruncated,
    "terminal runner captures both streams and the nonzero exit status"
)
let largeOutputResult = try terminalRunner.run(
    "printf '%*s' 1100000 '' | tr ' ' O; printf '%*s' 1100000 '' | tr ' ' E >&2; exit 7"
)
check(
    largeOutputResult.standardOutput == String(repeating: "O", count: 1_048_576)
        && largeOutputResult.standardError == String(repeating: "E", count: 1_048_576)
        && largeOutputResult.exitCode == 7
        && largeOutputResult.outputWasTruncated,
    "terminal runner drains large streams concurrently and marks the capture limit"
)

check(!terminalResult.wasInterrupted, "a command that ends by itself is not reported as interrupted")

let interruptedMarker = directory.appendingPathComponent("interrupted-started")
let interruption = TerminalCommandInterruption()
interrupt(interruption, onceExists: interruptedMarker)
let interruptedAt = ProcessInfo.processInfo.systemUptime
let interruptedResult = try terminalRunner.run(
    "sleep 6 & child=$!; printf \"$child\"; touch '\(interruptedMarker.path)'; wait; printf 'after'",
    interruption: interruption
)
check(
    interruptedResult.wasInterrupted
        && ProcessInfo.processInfo.systemUptime - interruptedAt < 4,
    "interrupting a running command ends it early"
)
let interruptedChild = Int32(interruptedResult.standardOutput)
check(
    interruptedChild != nil,
    "an interrupted command keeps the output captured so far"
)
check(
    processDisappears(interruptedChild ?? 0, within: 2),
    "interrupting a command also ends the processes it started"
)

let stubbornMarker = directory.appendingPathComponent("stubborn-started")
let stubbornInterruption = TerminalCommandInterruption()
interrupt(stubbornInterruption, onceExists: stubbornMarker)
let stubbornStartedAt = ProcessInfo.processInfo.systemUptime
let stubbornResult = try terminalRunner.run(
    "trap '' TERM; touch '\(stubbornMarker.path)'; for i in {1..60}; do sleep 0.1; done",
    interruption: stubbornInterruption
)
check(
    stubbornResult.wasInterrupted
        && ProcessInfo.processInfo.systemUptime - stubbornStartedAt < 4,
    "a command that ignores the interruption is forced to end"
)

let finishedInterruption = TerminalCommandInterruption()
let finishedResult = try terminalRunner.run("printf 'done'", interruption: finishedInterruption)
finishedInterruption.interrupt()
check(
    finishedResult.standardOutput == "done" && !finishedResult.wasInterrupted,
    "interrupting after the command has ended changes nothing"
)

let homePath = FileManager.default.homeDirectoryForCurrentUser.path
let sessionFolder = directory.appendingPathComponent("Cartella d'è \"prova\" $HOME", isDirectory: true)
try FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true)
// The temporary directory is a symbolic link, so compare the folders zsh itself reports.
let sessionPath = try terminalRunner.run("pwd", in: sessionFolder.path).workingDirectory
let homeResult = try terminalRunner.run("pwd")
check(
    homeResult.standardOutput == homePath + "\n" && homeResult.workingDirectory == homePath,
    "a session starts in the home folder"
)
let changedFolder = try terminalRunner.run("cd /usr && cd bin; (cd /tmp); exit 3")
check(
    changedFolder.workingDirectory == "/usr/bin" && changedFolder.exitCode == 3,
    "a command reports the folder it ends in and keeps its exit status"
)
let nextCommand = try terminalRunner.run("pwd", in: changedFolder.workingDirectory)
check(nextCommand.standardOutput == "/usr/bin\n", "the next command starts in the previous folder")
check(
    URL(fileURLWithPath: sessionPath).lastPathComponent == sessionFolder.lastPathComponent,
    "folders with quotes, accents, spaces, and dollar signs are kept"
)
let brokenCommand = try terminalRunner.run("cd /tmp; echo 'unclosed", in: "/usr")
check(
    brokenCommand.exitCode != 0 && brokenCommand.workingDirectory == "/usr",
    "a command that cannot be read keeps the previous folder"
)
try FileManager.default.removeItem(at: sessionFolder)
let missingFolder = try terminalRunner.run("pwd", in: sessionFolder.path)
check(missingFolder.standardOutput == homePath + "\n", "a deleted folder falls back to the home folder")
let folderMarker = directory.appendingPathComponent("folder-started")
let folderInterruption = TerminalCommandInterruption()
interrupt(folderInterruption, onceExists: folderMarker)
let interruptedFolder = try terminalRunner.run(
    "touch '\(folderMarker.path)'; sleep 6",
    in: "/usr",
    interruption: folderInterruption
)
check(
    interruptedFolder.wasInterrupted && interruptedFolder.workingDirectory == "/usr",
    "an interrupted command keeps the session folder"
)
// "trap" prints the shell's own exit report, so each check follows only its own temporary file.
func reportExists(in trapOutput: String) -> Bool {
    guard let name = trapOutput.firstMatch(of: /shortcut-terminal-[0-9A-F-]+/) else {
        fatalError("FAIL: the shell does not name its folder report")
    }
    return FileManager.default.fileExists(
        atPath: FileManager.default.temporaryDirectory.appendingPathComponent(String(name.output)).path
    )
}
let reportingCommand = try terminalRunner.run("(sleep 0.3) & trap")
usleep(600_000)
check(
    !reportExists(in: reportingCommand.standardOutput),
    "the runner leaves no temporary files behind"
)
let abandonedMarker = directory.appendingPathComponent("abandoned-command")
let abandoningApp = Process()
abandoningApp.executableURL = Bundle.main.executableURL
abandoningApp.arguments = [abandonedCommandArgument, abandonedMarker.path]
try abandoningApp.run()
let abandonedDeadline = Date().addingTimeInterval(5)
while !FileManager.default.fileExists(atPath: abandonedMarker.path), Date() < abandonedDeadline {
    usleep(20_000)
}
kill(abandoningApp.processIdentifier, SIGKILL)
abandoningApp.waitUntilExit()
usleep(1_500_000)
let abandonedReport = try String(contentsOf: abandonedMarker, encoding: .utf8)
check(
    !reportExists(in: abandonedReport),
    "a command that outlives the app leaves no temporary files behind"
)

let transferSourceURL = directory.appendingPathComponent("transfer-source.json")
let transferSource = try ShortcutStore(fileURL: transferSourceURL)
let exportedShortcut = try transferSource.create(
    name: "Exported website",
    action: .openWebsite(url: "https://transfer.example"),
    hotKey: ShortcutHotKey(keyCode: 51, modifiers: .command)
)
let exportedData = try transferSource.exportData()
let transferDestinationURL = directory.appendingPathComponent("transfer-destination.json")
let transferDestination = try ShortcutStore(fileURL: transferDestinationURL)
let destinationShortcut = try transferDestination.create(
    name: "Keep existing",
    action: .openWebsite(url: "https://existing.example"),
    hotKey: ShortcutHotKey(keyCode: 52, modifiers: .command)
)
try transferDestination.importShortcuts(from: exportedData)
check(
    transferDestination.shortcuts == [destinationShortcut, exportedShortcut],
    "JSON import merges exported shortcuts without replacing existing entries"
)
let reopenedTransferDestination = try ShortcutStore(fileURL: transferDestinationURL)
check(
    reopenedTransferDestination.shortcuts == [destinationShortcut, exportedShortcut],
    "imported shortcuts persist and reopen"
)

let staleFilePath = directory.appendingPathComponent("missing-\(UUID().uuidString).txt").path
let staleApplicationPath = directory.appendingPathComponent("Missing-\(UUID().uuidString).app").path
let stalePathShortcuts = [
    ShortcutDefinition(
        name: "Stale file",
        action: .openItem(path: staleFilePath),
        hotKey: ShortcutHotKey(keyCode: 53, modifiers: .command)
    ),
    ShortcutDefinition(
        name: "Stale application",
        action: .openApplication(path: staleApplicationPath),
        hotKey: ShortcutHotKey(keyCode: 54, modifiers: .command)
    )
]
let stalePathStore = try ShortcutStore(
    fileURL: directory.appendingPathComponent("stale-paths.json")
)
try stalePathStore.importShortcuts(from: JSONEncoder().encode(stalePathShortcuts))
check(
    stalePathStore.shortcuts == stalePathShortcuts,
    "import preserves stale absolute file and application paths"
)

let atomicImportURL = directory.appendingPathComponent("atomic-import.json")
let atomicImportStore = try ShortcutStore(fileURL: atomicImportURL)
let atomicExisting = try atomicImportStore.create(
    name: "Existing import target",
    action: .openWebsite(url: "https://atomic.example"),
    hotKey: ShortcutHotKey(keyCode: 55, modifiers: .command)
)
let atomicBaseline = try Data(contentsOf: atomicImportURL)
let safeIncoming = ShortcutDefinition(
    name: "Would be added",
    action: .openWebsite(url: "https://safe.example"),
    hotKey: ShortcutHotKey(keyCode: 56, modifiers: .command)
)
let malformedPayload = Data(
    "[\(String(decoding: try JSONEncoder().encode(safeIncoming), as: UTF8.self)),{}]".utf8
)
expectError({
    try atomicImportStore.importShortcuts(from: malformedPayload)
}, "malformed import is rejected")
let unchangedAfterMalformed = try Data(contentsOf: atomicImportURL) == atomicBaseline
check(
    atomicImportStore.shortcuts == [atomicExisting]
        && unchangedAfterMalformed,
    "malformed import changes neither memory nor disk"
)

let duplicateIDIncoming = ShortcutDefinition(
    id: atomicExisting.id,
    name: "Duplicate ID",
    action: .openWebsite(url: "https://duplicate.example"),
    hotKey: ShortcutHotKey(keyCode: 57, modifiers: .command)
)
expectError({
    try atomicImportStore.importShortcuts(
        from: JSONEncoder().encode([safeIncoming, duplicateIDIncoming])
    )
}, "duplicate shortcut IDs reject the full import")
let unchangedAfterDuplicateID = try Data(contentsOf: atomicImportURL) == atomicBaseline
check(
    atomicImportStore.shortcuts == [atomicExisting]
        && unchangedAfterDuplicateID,
    "duplicate ID import changes neither memory nor disk"
)

let conflictingHotKeyIncoming = ShortcutDefinition(
    name: "Conflicting hotkey",
    action: .openWebsite(url: "https://hotkey.example"),
    hotKey: ShortcutHotKey(
        keyCode: atomicExisting.hotKey.keyCode,
        modifiers: atomicExisting.hotKey.modifiers,
        keyLabel: "P"
    )
)
expectError({
    try atomicImportStore.importShortcuts(
        from: JSONEncoder().encode([safeIncoming, conflictingHotKeyIncoming])
    )
}, "hotkey conflicts reject the full import")
let unchangedAfterHotKeyConflict = try Data(contentsOf: atomicImportURL) == atomicBaseline
check(
    atomicImportStore.shortcuts == [atomicExisting]
        && unchangedAfterHotKeyConflict,
    "hotkey conflict import changes neither memory nor disk"
)

let duplicateIncomingHotKey = ShortcutDefinition(
    name: "Duplicate imported hotkey",
    action: .openWebsite(url: "https://incoming.example"),
    hotKey: safeIncoming.hotKey
)
expectError({
    try atomicImportStore.importShortcuts(
        from: JSONEncoder().encode([safeIncoming, duplicateIncomingHotKey])
    )
}, "hotkey conflicts within an import reject the full import")
let unchangedAfterIncomingConflict = try Data(contentsOf: atomicImportURL) == atomicBaseline
check(
    atomicImportStore.shortcuts == [atomicExisting]
        && unchangedAfterIncomingConflict,
    "incoming hotkey conflict changes neither memory nor disk"
)

// Several things opened together.
let workActions: [ShortcutAction] = [
    .openApplication(path: applicationURL.path), .openWebsite(url: "https://example.com/mail"), .openItem(path: localFolderURL.path)
]
let workAction = ShortcutAction.openTogether(workActions)
let encodedWork = try JSONEncoder().encode(workAction)
let decodedWork = try JSONDecoder().decode(ShortcutAction.self, from: encodedWork)
check(
    decodedWork == workAction
        && String(decoding: encodedWork, as: UTF8.self).contains("\"type\":\"openTogether\""),
    "a group of things is saved with what it opens, in order"
)
let workStoreURL = directory.appendingPathComponent("together.json")
let workStore = try ShortcutStore(fileURL: workStoreURL)
let workShortcut = try workStore.create(name: "Lavoro", action: workAction, hotKey: firstHotKey)
let reopenedWorkStore = try ShortcutStore(fileURL: workStoreURL)
check(reopenedWorkStore.shortcuts == [workShortcut], "the group is still there after reopening the app")
check(
    workShortcut.matches(searchTerm: "archive") && workShortcut.matches(searchTerm: "example.com") && !workShortcut.matches(searchTerm: "missing"),
    "a group is found by any of its things"
)
check(
    workActions.map(\.targetName) == ["Test", "example.com", "Archive"] && ShortcutAction.convertFile.targetName == nil
        && ShortcutAction.openWebsite(url: "www.example.com/a").targetName == "example.com",
    "each thing has a short name"
)

@MainActor func refusal(_ actions: [ShortcutAction]) -> ShortcutError? {
    do { _ = try workStore.create(name: "Prova", action: .openTogether(actions), hotKey: ShortcutHotKey(keyCode: 99, modifiers: .command)) } catch { return error as? ShortcutError }
    return nil
}
check(refusal([]) == .invalidAction, "an empty group cannot be saved")
check(
    [ShortcutAction.runTerminalCommand(command: "ls"), .convertFile, .searchWeb, .openDefaultBrowser, .openTogether(workActions)]
        .allSatisfy { refusal([workActions[0], $0]) == .invalidAction },
    "a group only holds apps, sites, and files: never a command"
)
check(
    refusal([workActions[1], .openItem(path: "/tmp/\(UUID().uuidString)/Relazione.pdf")]) == .missing(["Relazione.pdf"]),
    "what is not there any more is named"
)
expectError({
    try workStore.importShortcuts(from: JSONEncoder().encode([ShortcutDefinition(
        name: "Nascosto", action: .openTogether([.runTerminalCommand(command: "ls")]), hotKey: ShortcutHotKey(keyCode: 98, modifiers: .command)
    )]))
}, "an import cannot hide a command in a group")
try workStore.importShortcuts(from: JSONEncoder().encode([ShortcutDefinition(
    name: "Altro Mac", action: .openTogether([.openApplication(path: "/Applications/Assente.app")]), hotKey: ShortcutHotKey(keyCode: 97, modifiers: .command)
)]))
check(workStore.shortcuts.count == 2, "a group made on another Mac can be imported")

nonisolated(unsafe) var openedTogether: [URL] = []
try ShortcutRunner(openURL: { openedTogether.append($0); return true }).run(workAction)
check(
    openedTogether.map(\.lastPathComponent) == ["Test.app", "mail", "Archive"],
    "running a group opens everything in order"
)
openedTogether = []
do {
    try ShortcutRunner(openURL: { openedTogether.append($0); return $0.lastPathComponent != "mail" })
        .run(.openTogether([.openItem(path: "/tmp/\(UUID().uuidString)/Relazione.pdf")] + workActions))
    fatalError("FAIL: a group that opens in part is reported")
} catch {
    check(
        openedTogether.count == 3 && error as? ShortcutError == .notOpened(["Relazione.pdf", "example.com"]),
        "one missing thing does not stop the others, and the message names what did not open"
    )
}
