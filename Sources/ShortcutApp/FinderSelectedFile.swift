import AppKit
import Foundation

@MainActor
struct FinderSelectedFileProvider {
    nonisolated static let appleScriptSource = """
    tell application "Finder"
        set chosenItems to selection
        set selectedPaths to {}
        repeat with chosenItem in chosenItems
            try
                set end of selectedPaths to POSIX path of (contents of chosenItem as alias)
            on error
                return {}
            end try
        end repeat
        return selectedPaths
    end tell
    """

    private let isFinderFrontmost: () -> Bool
    private let selectionPaths: () -> [String]?

    init(
        isFinderFrontmost: @escaping () -> Bool = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        },
        selectionPaths: @escaping () -> [String]? = {
            FinderSelectedFileProvider.queryFinderSelectionPaths()
        }
    ) {
        self.isFinderFrontmost = isFinderFrontmost
        self.selectionPaths = selectionPaths
    }

    func selectedFileURLs() -> [URL]? {
        guard isFinderFrontmost() else { return nil }
        guard let paths = selectionPaths(), !paths.isEmpty else { return nil }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey]),
                  values.isRegularFile == true,
                  values.isReadable == true else {
                return nil
            }
        }
        return urls
    }

    nonisolated static func queryFinderSelectionPaths() -> [String]? {
        guard let script = NSAppleScript(source: appleScriptSource) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        guard error == nil,
              result.descriptorType == typeAEList,
              result.numberOfItems > 0 else { return nil }
        var paths: [String] = []
        for index in 1...result.numberOfItems {
            guard let path = result.atIndex(index)?.stringValue, !path.isEmpty else { return nil }
            paths.append(path)
        }
        return paths
    }
}
