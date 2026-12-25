import AppKit
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
@main
enum FinderSelectionChecks {
    static func main() throws {
        if let script = NSAppleScript(source: FinderSelectedFileProvider.appleScriptSource) {
            var error: NSDictionary?
            let compiled = script.compileAndReturnError(&error)
            check(compiled && error == nil, "Finder selection AppleScript compiles")
        } else {
            check(false, "Finder selection AppleScript compiles")
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finder-selection-checks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let appunti = root.appendingPathComponent("Appunti.md")
        let spaced = root.appendingPathComponent(" nota .md")
        let unicode = root.appendingPathComponent("résumé.md")
        for file in [appunti, spaced, unicode] {
            try Data("contenuto".utf8).write(to: file)
        }

        let single = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [appunti.path] }
        )
        check(
            single.selectedFileURLs() == [appunti],
            "single Finder selection returns a one-file array"
        )

        let multiple = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [appunti.path, spaced.path, unicode.path] }
        )
        check(
            multiple.selectedFileURLs()?.map(\.path) == [appunti.path, spaced.path, unicode.path]
                && multiple.selectedFileURLs()?.last?.lastPathComponent == "résumé.md",
            "multiple Finder selection preserves order, spaces, and Unicode paths"
        )

        var queried = false
        let background = FinderSelectedFileProvider(
            isFinderFrontmost: { false },
            selectionPaths: {
                queried = true
                return [appunti.path]
            }
        )
        check(
            background.selectedFileURLs() == nil && !queried,
            "Finder not frontmost returns nil without querying selection"
        )

        let noSelection = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { nil }
        )
        let emptySelection = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [] }
        )
        check(
            noSelection.selectedFileURLs() == nil && emptySelection.selectedFileURLs() == nil,
            "missing or empty Finder selection returns nil"
        )

        let directory = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [appunti.path, root.path] }
        )
        check(
            directory.selectedFileURLs() == nil,
            "mixed file and directory selection rejects the whole selection"
        )

        let missing = root.appendingPathComponent("mancante.md")
        let missingProvider = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [appunti.path, missing.path] }
        )
        check(
            missingProvider.selectedFileURLs() == nil,
            "selection containing a missing file rejects the whole selection"
        )

        let unreadable = root.appendingPathComponent("privato.md")
        try Data("privato".utf8).write(to: unreadable)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: unreadable.path) }
        let unreadableProvider = FinderSelectedFileProvider(
            isFinderFrontmost: { true },
            selectionPaths: { [appunti.path, unreadable.path] }
        )
        check(
            unreadableProvider.selectedFileURLs() == nil,
            "selection containing an unreadable file rejects the whole selection"
        )
    }
}
