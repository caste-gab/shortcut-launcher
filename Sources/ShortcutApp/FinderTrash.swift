import AppKit

/// The Trash belongs to the Finder: only it can empty it, and macOS asks the user whether this app may talk to it.
enum FinderTrash {
    /// The Finder has a warning of its own, unless the user has turned it off: then it comes to the front. Nobody waits
    /// for the end, because a full Trash takes a while.
    static let script = """
    with timeout of 10 seconds
        tell application "Finder"
            if not (exists item 1 of trash) then return
            if warns before emptying of trash then activate
            ignoring application responses
                empty trash
            end ignoring
        end tell
    end timeout
    """

    /// Waits for the answer of the user the first time, so it is not for the main thread.
    static func isAllowed() -> Bool {
        guard let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder").aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(finder, typeWildCard, typeWildCard, true) == noErr
    }

    /// False when the Finder did not listen.
    @MainActor
    static func empty() -> Bool {
        var problem: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&problem)
        return problem == nil
    }
}
