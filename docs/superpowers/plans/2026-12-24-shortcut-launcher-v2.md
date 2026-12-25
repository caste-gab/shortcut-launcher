# Shortcut Launcher V2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the isolated V2 copy with a background terminal action, output toasts, safe JSON transfer, the approved neutral icon, and verified UI stability.

**Architecture:** Keep the existing Swift package and extend `ShortcutCore` for terminal action data, command execution, and safe import. Route command results through the existing app model to an app-owned floating toast panel; use AppKit file panels for transfer.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Foundation, macOS 14+, existing Swift package only.

**Spec:** `docs/superpowers/specs/2026-12-24-shortcut-launcher-v2-design.md`

## Global Constraints

- All changes belong in the V2 folder; do not modify V1.
- Keep V2 bundle identifier `com.example.shortcutlauncher.v2` and Application Support directory `ShortcutLauncherV2`.
- Run terminal commands with `/bin/zsh -lc` from the current user's home directory, off the UI thread, without opening Terminal.
- Cap captured stdout and stderr independently at 1 MiB, drain both pipes, and mark truncated output.
- Keep at most 10 toast results including the visible result; preserve the visible toast, discard the oldest pending result, and report skipped results on the next toast.
- Import JSON atomically and merge without replacing existing shortcuts.
- Require one native confirmation before importing any JSON containing terminal commands; show up to five previews, 200 characters each.
- Use the neutral graphite / stone gray / ivory route icon; add no external dependencies.
- Scale the conversion overlay uniformly only when the visible screen cannot fit its 460×500-point layout; never upscale.
- Keep macOS 14+ and Swift 6 compatibility.

## Review Focus

- Empty or whitespace-only command strings must be rejected before persistence.
- Commands that write both stdout and stderr or exit nonzero must complete without blocking the UI and preserve their output and exit status; output beyond 1 MiB per stream is drained and marked truncated.
- Imports with stale absolute paths must remain transferable, while malformed JSON or identity/hotkey conflicts must leave the store unchanged.
- Re-importing shortcuts must not overwrite V2 data or create duplicate IDs/hotkeys.
- Imported terminal commands must not be added without explicit confirmation; cancel must preserve both memory and disk.
- Under a burst of large terminal outputs, the queue must stay at 10 results and disclose dropped pending results.
- The conversion overlay must remain inside small and edge-positioned visible frames, without shrinking on normal displays.

---

### Task 1: Isolate the V2 app identity and storage

**Files:**
- Modify: `scripts/build-app.sh`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`

**Interfaces:**
- Produces a V2 app bundle with identifier `com.example.shortcutlauncher.v2`.
- Stores user data under `~/Library/Application Support/ShortcutLauncherV2/shortcuts.json`.

- [x] **Step 1: Verify the current V2 bundle and storage are not yet isolated**

Run: `grep -n 'com.example.shortcutlauncher\|ShortcutLauncher' scripts/build-app.sh Sources/ShortcutApp/ShortcutApp.swift`
Expected: the copied V1 identifier and directory are present.

- [x] **Step 2: Update the V2 bundle identifier and support directory**

Use the exact values above; leave display name and V1 files unchanged.

- [x] **Step 3: Build and verify the bundle identity**

Run: `./scripts/build-app.sh`
Run: `plutil -extract CFBundleIdentifier raw -o - dist/ShortcutApp.app/Contents/Info.plist`
Expected: `com.example.shortcutlauncher.v2`.

---

### Task 2: Add terminal action persistence and validation

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Add `ShortcutAction.runTerminalCommand(command: String)`.
- Add its Codable tag `runTerminalCommand` with `value` as the command string.
- Search should match the saved command; create/update must reject an empty or whitespace-only command.

- [x] **Step 1: Add failing core checks**

Assert JSON round-trip, search by command text, valid command persistence, and rejection of whitespace-only commands.

- [x] **Step 2: Run the core checks to verify failure**

Run: `swift run ShortcutCoreChecks`
Expected: new assertions fail because the action case is not implemented.

- [x] **Step 3: Implement the action case**

Update Codable encoding/decoding, store validation, and search matching without changing existing action encodings.

- [x] **Step 4: Run the core checks**

Run: `swift run ShortcutCoreChecks`
Expected: all legacy and new assertions pass.

---

### Task 3: Execute commands and capture results

**Files:**
- Create: `Sources/ShortcutCore/TerminalCommandRunner.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Add `TerminalCommandResult: Equatable, Sendable` with `standardOutput: String`, `standardError: String`, `exitCode: Int32`, and `outputWasTruncated: Bool`.
- Add `TerminalCommandRunner.run(_ command: String) throws -> TerminalCommandResult`.

- [x] **Step 1: Add failing process checks**

Assert that `printf` output reaches stdout, stderr is captured separately, a command exiting with status 7 returns exit code 7, and large output drains without deadlock and reports truncation.

- [x] **Step 2: Run the core checks to verify failure**

Run: `swift run ShortcutCoreChecks`
Expected: the new runner assertions fail because the runner is missing.

- [x] **Step 3: Implement the runner**

Use `/bin/zsh -lc`, drain stdout and stderr concurrently, capture up to 1 MiB from each stream, mark truncation, and return the process status. The app will call this synchronous runner from a detached task.

- [x] **Step 4: Run the core checks**

Run: `swift run ShortcutCoreChecks`
Expected: all runner assertions pass without deadlock.

---

### Task 4: Configure and run the terminal action from the app

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Sources/ShortcutApp/ShortcutOrdering.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Create: `Sources/ShortcutApp/TerminalOutputToast.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`
- Modify: `Tests/ShortcutOrderingChecks/main.swift`

**Interfaces:**
- Add `ShortcutActionChoice.terminalCommand`.
- The editor exposes a multiline command field and maps it to `.runTerminalCommand(command:)`.
- `TerminalOutputToastCoordinator.show(_ result: TerminalCommandResult)` displays output and exit status in the app-owned toast panel.

- [x] **Step 1: Update editor checks**

Assert the editor offers the terminal action, saves a non-empty command, disables save for whitespace-only input, and sorts terminal commands into their own final action group.

- [x] **Step 2: Run the standalone editor check and confirm it fails**

Use the existing standalone check pattern:

```sh
CHECK_DIR="${TMPDIR%/}/shortcut-v2-editor-check"
mkdir -p "$CHECK_DIR"
swiftc -parse-as-library -emit-module -emit-library -module-name ShortcutCore Sources/ShortcutCore/ShortcutCore.swift -emit-module-path "$CHECK_DIR/ShortcutCore.swiftmodule" -o "$CHECK_DIR/libShortcutCore.dylib"
swiftc -parse-as-library -emit-module -emit-library -module-name ShortcutConversion Sources/ShortcutConversion/ConversionTarget.swift Sources/ShortcutConversion/FileConversionService.swift Sources/ShortcutConversion/NativeConversionProvider.swift Sources/ShortcutConversion/MarkdownPDFConversionProvider.swift -emit-module-path "$CHECK_DIR/ShortcutConversion.swiftmodule" -o "$CHECK_DIR/libShortcutConversion.dylib"
swiftc -parse-as-library -I "$CHECK_DIR" -L "$CHECK_DIR" -lShortcutCore -lShortcutConversion -framework AppKit -framework SwiftUI -framework UniformTypeIdentifiers -framework QuickLookThumbnailing -framework AVFoundation -framework ImageIO -framework PDFKit -framework CoreText -o "$CHECK_DIR/shortcut-editor-checks" Sources/ShortcutApp/SettingsShortcutEvent.swift Sources/ShortcutApp/ShortcutEditorView.swift Sources/ShortcutApp/CircleMenuLayout.swift Sources/ShortcutApp/CircleConversionMenuView.swift Sources/ShortcutApp/ConversionMenuModel.swift Tests/ShortcutEditorActionChecks/main.swift
env DYLD_LIBRARY_PATH="$CHECK_DIR" "$CHECK_DIR/shortcut-editor-checks"
```

Expected: new terminal-action assertions fail because the editor choice/mapping and action-type ordering are missing.

- [x] **Step 3: Route terminal actions through a background task**

Keep non-terminal actions on the existing runner path; show the toast after command completion, including nonzero exits and empty successful output.

- [x] **Step 4: Add the capsule toast panel**

Place it at the lower-right of the active screen, queue results, allow dismissal, and auto-dismiss each after 8 seconds.

- [x] **Step 5: Build the app**

Run: `swift build --product ShortcutApp`
Expected: the app compiles with the new editor and toast flow.

- [x] **Step 6: Smoke-test the V2 list with a temporary home; verify the runner-to-toast path with stdout, stderr, exit code 7, and queued dismissal. macOS denied System Events keyboard injection, so the real list/hotkey trigger was not manually fired.**

Create a shortcut using `printf 'V2 output'`, run it from the list and by hotkey, then verify the capsule appears and no Terminal window opens.

---

### Task 5: Add safe JSON import and export

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`

**Interfaces:**
- Add `ShortcutStore.exportData() throws -> Data`.
- Add `ShortcutStore.importShortcuts(from data: Data) throws`.
- Import validates the whole payload and merges atomically; duplicate IDs or hotkeys reject the full import. Absolute local paths may be stale and are preserved.

- [x] **Step 1: Add failing transfer checks**

Assert JSON export/import round-trip, import of stale absolute file paths, and no store/disk mutation after malformed input or ID/hotkey conflicts.

- [x] **Step 2: Run the core checks to verify failure**

Run: `swift run ShortcutCoreChecks`
Expected: new transfer assertions fail because the APIs are missing.

- [x] **Step 3: Implement atomic export and merge**

Use the existing JSON representation. Validate all records and conflicts before the single atomic store write.

- [x] **Step 4: Add native import/export controls**

Use `NSOpenPanel` and `NSSavePanel`; surface errors through the existing app alert and refresh shortcut/hotkey state after a successful import.

- [x] **Step 5: Run checks and build**

Run: `swift run ShortcutCoreChecks`
Run: `swift build --product ShortcutApp`
Expected: all transfer checks pass and the UI compiles.

---

### Task 6: Ship the neutral route icon

**Files:**
- Modify: `Assets/AppIcon.svg`
- Modify: `Assets/AppIcon.icns`
- Modify: `docs/roadmap-v2.md`

- [x] **Step 1: Replace the SVG with the approved route concept**

Use graphite, stone gray, and ivory; keep a clear silhouette at small sizes.

- [x] **Step 2: Regenerate the ICNS using macOS tools**

Use the installed native conversion tools; do not add a dependency.

- [x] **Step 3: Verify icon packaging**

Run: `file Assets/AppIcon.icns`
Run: `./scripts/build-app.sh`
Expected: a valid ICNS is packaged into the V2 app.

- [x] **Step 4: Update only the V2 roadmap**

Remove the superseded Gemini Helium instruction and mark the completed icon/terminal/import-export items accurately.

---

### Task 7: Initial visual stability pass

**Files:**
- Modify only files that contain a reproducible visual defect.
- Modify: `README.md`

- [x] **Step 1: Check conversion geometry and existing behavior**

Run: `swift run ShortcutCoreChecks`
Run: `swift run ShortcutConversionChecks`
Run the standalone editor check from Task 4, Step 2.

- [x] **Step 2: Inspect list/editor/toolbar and toast screenshots; verify the conversion overlay via activation and edge-geometry checks. No other reproducible clipping or overlap found.**

Fix only concrete clipping, overlap, or state-rendering defects. Check conversion overlay placement at each screen edge and on a smaller visible frame.

- [x] **Step 3: Update README**

Document the terminal action, temporary output toast, JSON transfer behavior, V2 data isolation, and build/check commands.

- [x] **Step 4: Run initial verification**

Run: `swift run ShortcutCoreChecks`
Run: `swift run ShortcutConversionChecks`
Run: `swift build --product ShortcutApp`
Run: `./scripts/build-app.sh`
Expected: all checks pass and the V2 app bundle is produced.

---

### Task 8: Confirm terminal commands before JSON import

**Files:**
- Create: `Sources/ShortcutApp/TerminalCommandImportConfirmation.swift`
- Create: `Tests/TerminalCommandImportConfirmationChecks/main.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `README.md`

**Interfaces:**
- `TerminalCommandImportConfirmation.preview(for shortcuts: [ShortcutDefinition]) -> String?` returns `nil` when no terminal action exists; otherwise it includes the warning, up to five command names and 200 characters per command, and a count for omitted commands.
- `TerminalCommandImportConfirmation.confirm(_ shortcuts: [ShortcutDefinition]) -> Bool` returns true for non-terminal imports or when the user explicitly confirms; cancel must leave the store unchanged.

- [x] **Step 1: Add failing preview checks**

Assert no prompt preview for ordinary shortcuts, a warning and command preview for terminal actions, per-command 200-character truncation, and a count when more than five commands are present.

- [x] **Step 2: Run the standalone confirmation checks and verify failure**

Expected: compilation fails because the preview/confirmation helper is missing.

- [x] **Step 3: Implement the bounded native confirmation**

Show one warning before `ShortcutStore.importShortcuts(from:)`; if the user cancels, return without calling the store.

- [x] **Step 4: Run confirmation checks and build the app**

Expected: preview checks pass and `swift build --product ShortcutApp` succeeds.

---

### Task 9: Bound and test the terminal toast queue

**Files:**
- Modify: `Sources/ShortcutApp/TerminalOutputToast.swift`
- Create: `Tests/TerminalOutputToastChecks/main.swift`
- Modify: `README.md`

**Interfaces:**
- `TerminalOutputToastQueue` holds at most 10 `TerminalCommandResult` values, keeps the visible/oldest result, discards the oldest pending result at capacity, and counts drops.
- `TerminalOutputToastQueue.first`, `.count`, and `.droppedCount` are read-only; `enqueue(_:)`, `dequeue()`, and `takeDroppedCount()` manage queue state.
- `TerminalOutputToastCoordinator.dismissCurrent()` advances the queue for both the close button and timeout.
- The next displayed toast reports how many pending outputs were dropped.

- [x] **Step 1: Add failing queue and panel checks**

Assert FIFO order, oldest-pending eviction, the dropped-result count, manual dismissal advancing to the next visible panel, and automatic advancement after 8 seconds.

- [x] **Step 2: Run the standalone toast checks and verify failure**

Expected: compilation fails because the bounded queue interface is missing.

- [x] **Step 3: Implement the bounded queue and disclosure**

Preserve the visible result, evict `queue[1]` when 10 results are pending, and display the accumulated drop count on the next toast.

- [x] **Step 4: Run toast checks and build the app**

Expected: all queue/panel assertions pass and `swift build --product ShortcutApp` succeeds.

---

### Task 10: Fit the conversion overlay on small screens

**Files:**
- Modify: `Sources/ShortcutApp/CircleMenuLayout.swift`
- Modify: `Sources/ShortcutApp/ConversionOverlayController.swift`
- Modify: `Sources/ShortcutApp/CircleConversionMenuView.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`
- Modify: `README.md`

**Interfaces:**
- `CircleMenuLayout.scale(fitting visibleFrame: CGRect) -> CGFloat` is 1 on normal frames and shrinks only enough to fit both dimensions.
- The coordinator scales the existing 460×500-point SwiftUI content uniformly and positions the resulting window inside `NSScreen.visibleFrame`.

- [x] **Step 1: Add failing small-frame geometry checks**

Assert scale 1 for a normal screen, scale below 1 for a 360×320-point frame, and that the fitted window origin plus size stays inside that frame.

- [x] **Step 2: Run geometry checks and verify failure**

Expected: compilation fails because `CircleMenuLayout.scale(fitting:)` is missing.

- [x] **Step 3: Scale only when the visible frame is smaller**

Use the fitted window size for placement and apply the same scale to the existing menu content.

- [x] **Step 4: Run geometry, activation, editor, and app checks**

Expected: normal-screen layout remains unchanged, the small-frame layout fits, and the conversion activation check still passes.

---

### Task 11: Final V2 verification

- [x] Run `swift run ShortcutCoreChecks`.
- [x] Run `swift run ShortcutConversionChecks`.
- [x] Run standalone editor, ordering, settings, status icon, Finder, conversion activation, import-confirmation, and toast checks.
- [x] Run `swift build --product ShortcutApp` and `./scripts/build-app.sh`.
- [x] Verify `com.example.shortcutlauncher.v2`, AppIcon packaging, and Automation usage text.
