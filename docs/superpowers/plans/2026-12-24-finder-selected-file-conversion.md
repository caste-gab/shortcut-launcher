# Finder Selected File Conversion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** When a `Converti file` shortcut is triggered with exactly one readable file selected in the frontmost Finder window, open the circular conversion menu for that file without showing `NSOpenPanel`; otherwise preserve the panel fallback.

**Architecture:** A new `FinderSelectedFileProvider` validates the frontmost Finder selection via `NSAppleScript` plus Swift file checks. `ConversionOverlayCoordinator` chooses the direct overlay route or the existing panel route; the app bundle declares Automation usage and README documents behavior and fallback.

**Tech Stack:** Swift 6, AppKit (`NSAppleScript`, `NSWorkspace`, `NSOpenPanel`), Foundation `FileManager`, standalone Swift checks, shell bundle checks.

**Spec:** `docs/superpowers/specs/2026-12-24-finder-selected-file-conversion-design.md`

## Global Constraints

- macOS 14+, native Apple APIs only; no external helper processes or new dependencies.
- Only exactly one regular readable file selected in the frontmost Finder is used directly; every other case falls back to the existing `NSOpenPanel`.
- Do not change the circular menu, conversion engine, output naming, source preservation, progress, or `Esc` behavior.
- The bundle must include `NSAppleEventsUsageDescription`; denied Automation permission must fall back without crashing.
- The workspace has no Git metadata: do not run `git commit`; verify with checks and a release build.

## Review Focus

- Finder not frontmost must return `nil` without executing AppleScript, avoiding an unnecessary Automation prompt.
- No selection, multiple selection, folder/package, missing/unreadable path, script error, or denied permission must return `nil` and keep the panel fallback.
- Filenames with leading/trailing spaces or non-ASCII characters must round-trip exactly without trimming.
- The selected-file route must create the overlay without creating an `NSOpenPanel`; the panel route must remain unchanged.
- Existing conversion/core/editor/ordering/settings/icon checks and release bundle icon checks must stay green.

---

### Task 1: Finder selection provider and standalone checks

**Files:**
- Create: `Sources/ShortcutApp/FinderSelectedFile.swift`
- Create: `Tests/FinderSelectionChecks/main.swift`

**Interfaces:**
- Consumes: AppKit `NSAppleScript`, `NSWorkspace.shared.frontmostApplication`, Foundation `FileManager`.
- Produces: `@MainActor struct FinderSelectedFileProvider` with `static let appleScriptSource: String`, `init(isFinderFrontmost: @escaping () -> Bool = ..., selectionPath: @escaping () -> String? = ...)`, and `func selectedFileURL() -> URL?`.

- [x] **Step 1: Write failing checks** in `Tests/FinderSelectionChecks/main.swift`:
  - Compile `FinderSelectedFileProvider.appleScriptSource` with `NSAppleScript` and `compileAndReturnError`.
  - Create temp regular file `Appunti.md`; frontmost true + path returns its URL.
  - File named `" nota .md"` returns exact URL path without trimming spaces.
  - Frontmost false returns `nil` and does not invoke the selection-path closure.
  - `nil` path, empty path, directory path, missing path, and chmod-000 file path each return `nil`.
- [x] **Step 2: Run `swiftc -parse-as-library Sources/ShortcutApp/FinderSelectedFile.swift Tests/FinderSelectionChecks/main.swift -o "$TMPDIR/finder-selection-checks" && "$TMPDIR/finder-selection-checks"`.** Expected: compile failure because `FinderSelectedFileProvider` does not exist.
- [x] **Step 3: Implement `Sources/ShortcutApp/FinderSelectedFile.swift`.** The AppleScript returns `""` unless `count of selection` is 1, then returns `POSIX path of (item 1 of selection as alias)`; Swift validates regular file + readable and preserves the path exactly.
- [x] **Step 4: Re-run the Task 1 command.** Expected: all checks PASS.
- [x] **Step 5: Record Task 1 completion in the ledger** (no Git commit).

### Task 2: Coordinator route, bundle metadata, and release verification

**Files:**
- Modify: `Sources/ShortcutApp/ConversionOverlayController.swift`
- Modify: `scripts/build-app.sh`
- Modify: `README.md`
- Create: `Tests/ConversionActivationChecks/main.swift`
- Create: `Tests/AppBundleAutomationChecks/main.sh`

**Interfaces:**
- Consumes: `FinderSelectedFileProvider.selectedFileURL()`, existing `ConversionOverlayCoordinator.show(sourceURL:)`, existing `chooseFileAndPresent()` panel code.
- Produces: `ConversionOverlayCoordinator.init(selectedFileURL: @escaping () -> URL? = { FinderSelectedFileProvider().selectedFileURL() })`; `chooseFileAndPresent()` uses `selectedFileURL()` first and calls `show(sourceURL:)` directly when non-nil, else runs existing `NSOpenPanel` flow.

- [x] **Step 1: Write failing activation check** in `Tests/ConversionActivationChecks/main.swift`: under `@MainActor`, create a temp Markdown file, instantiate `ConversionOverlayCoordinator(selectedFileURL: { fileURL })`, call `chooseFileAndPresent()`, assert one `ConversionOverlayWindow` exists and no `NSOpenPanel` exists, then call `close()`.
- [x] **Step 2: Run activation check** compiling `FinderSelectedFile.swift`, `CircleMenuLayout.swift`, `ConversionMenuModel.swift`, `CircleConversionMenuView.swift`, `ConversionOverlayController.swift`, and `Tests/ConversionActivationChecks/main.swift` against the debug `ShortcutConversion` module/library. Expected: compile failure because `ConversionOverlayCoordinator` has no `selectedFileURL` initializer.
- [x] **Step 3: Add failing bundle metadata check** `Tests/AppBundleAutomationChecks/main.sh` extracting `NSAppleEventsUsageDescription` from `dist/ShortcutApp.app/Contents/Info.plist` with `plutil`; run `sh Tests/AppBundleAutomationChecks/main.sh dist/ShortcutApp.app`. Expected: FAIL because the current bundle lacks the key.
- [x] **Step 4: Update `ConversionOverlayCoordinator`** with the injectable provider, route direct selected file to `show(sourceURL:)` after `close()`, and leave panel presentation unchanged for the nil path.
- [x] **Step 5: Add `NSAppleEventsUsageDescription`** to the Info.plist written by `scripts/build-app.sh`, with Italian text explaining reading the Finder selection; update `README.md` with direct-selection behavior, fallback, and first-use Automation permission.
- [x] **Step 6: Run all checks and rebuild**:
  - Task 1 finder checks PASS
  - Activation checks PASS
  - `swift run ShortcutCoreChecks` 46 PASS
  - `swift run ShortcutConversionChecks` 37 PASS
  - standalone editor/menu 22 PASS, ordering 8 PASS, settings 11 PASS, status-bar icon 3 PASS
  - `swift build --product ShortcutApp` PASS
  - `./scripts/build-app.sh` PASS
  - `sh Tests/AppBundleIconChecks/main.sh dist/ShortcutApp.app` PASS
  - `sh Tests/AppBundleAutomationChecks/main.sh dist/ShortcutApp.app` PASS
- [x] **Step 7: Attempt a temporary-directory smoke of the AppleScript selection behavior** if Automation permission allows without touching the user’s files; otherwise record that first-use permission/UI click path remains manually verified.
- [x] **Step 8: Record Task 2 completion in the ledger.**
