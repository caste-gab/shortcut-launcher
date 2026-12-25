# Shortcut Launcher V2 — Design

## Intent

Ship a separate V2 of the existing native macOS shortcut launcher without changing V1. V2 adds a configurable background shell command with visible output, shortcut import/export, and the approved neutral “launch route” icon.

## Approaches

1. **Copy V1 into a sibling V2 folder — selected.** Preserves the working SwiftUI/Swift package and keeps changes isolated.
2. **Add a V2 mode to V1 — rejected.** Would mix behavior and user data, contrary to the request to keep V1 untouched.
3. **Rebuild V2 from scratch — rejected.** Adds migration and regression risk without a product benefit.

## Goals

- Keep all implementation changes in the V2 folder.
- Preserve existing shortcut actions and add one new action: a terminal command.
- Run the configured command without opening Terminal and show its output in floating capsule toasts.
- Import/export shortcuts through a portable JSON file without replacing existing shortcuts.
- Replace the app icon with the selected route concept in graphite, stone gray, and ivory.
- Audit existing UI geometry and fix concrete visual defects found during verification.

## Non-goals

- Do not add unspecified action types, command parameters, or a terminal emulator.
- Do not automatically migrate or share V1 shortcut data.
- Do not add dependencies or redesign unrelated screens.
- Do not build persistent command history or long-running process controls.

## Decisions and constraints

- V2 uses bundle identifier `com.example.shortcutlauncher.v2` and Application Support directory `ShortcutLauncherV2`; V1 keeps its existing identity and data.
- The terminal editor creates an interactive command action without storing the user's new command. Activating it opens a focused floating capsule where the user enters a command and presses Return; saved commands from older V2 builds are preserved as editable capsule drafts and never auto-executed. V2 runs submitted commands as `/bin/zsh -lc` from the user's home directory, off the UI thread, and waits for completion.
- The same app-owned floating panel transitions from command input to running status to stdout, stderr, and exit status. It appears at the lower-right of the active screen, can be dismissed, and auto-dismisses 8 seconds after a result appears. The FIFO queue holds at most 10 results including the visible one; when full, preserve the visible result, discard the oldest pending result, and show the number skipped in the next capsule. Each output stream is capped at 1 MiB to bound memory, with truncation clearly indicated. Empty successful output gets a completion message. Output is temporary and is not written to disk.
- JSON import merges into the V2 store. It is all-or-nothing: malformed records, duplicate IDs, or hotkey conflicts reject the import without changing saved data. Absolute file/app paths are preserved even when they do not exist on the importing Mac, so transfers remain possible; users can edit stale paths later. If the file contains terminal commands, show one native confirmation before merging, with a warning and bounded previews (up to five commands, 200 characters each); explain that imported text is a draft and only runs after Return in the capsule. Cancelling leaves the store unchanged.
- Export writes the current shortcut definitions to JSON through a native save panel.
- Only the terminal action is added beyond the existing actions. Visual bug work is limited to reproducible issues found in the existing shortcut list/editor/conversion overlay; no specific intermittent repro has been provided. If the conversion overlay's visible frame is smaller than its 460×500-point layout, scale it down uniformly to fit and never upscale it.
- No third-party dependencies. Keep macOS 14+ and Swift 6.

## Builder calls

- Keep the existing app display name; distinguish V2 through its bundle identifier and separate build folder.
- Make no changes to the V1 source, assets, or saved data.
- Use a hand-authored vector for the approved neutral route icon because the image-generation service is unavailable.
