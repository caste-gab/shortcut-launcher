# Multi-file Conversion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert a multi-file selection in sequence to one format chosen from the circular menu.

**Architecture:** Return a validated array from Finder or `NSOpenPanel`, compute the intersection of destinations in `ConversionMenuModel`, then run each conversion sequentially through the existing `FileConversionService`. Keep batch counts, partial successes, and failures in the model so the existing overlay and close-after-conversion preference can report/close once at the end.

**Tech Stack:** Swift 6, AppKit, SwiftUI, Foundation, existing `FileConversionService`.

**Spec:** `docs/superpowers/specs/2026-12-24-multi-file-conversion-design.md`

## Global Constraints

- Use only Apple APIs and existing dependencies.
- Keep original files and existing outputs untouched; reuse collision-safe output naming in `FileConversionService`.
- Show only formats supported by every selected file.
- Convert sequentially; continue after an individual file failure and retain successful outputs.
- Apply close-after-conversion only after the batch ends; keep the overlay open if every file fails or the user cancels.

## Review Focus

- **Invalid/mixed Finder selection:** never silently omit a selected item; reject the whole direct selection and fall back to `NSOpenPanel`. Test a folder or unreadable file among valid files in Task 1.
- **Path fidelity:** spaces and Unicode in multiple file names survive AppleScript and URL validation. Test in Task 1.
- **No shared destination:** a batch with disjoint supported targets presents no conversion targets and creates no output. Test in Task 2.
- **Partial failure:** a middle file failure does not prevent later files from converting, and the final summary names failures. Test in Task 2.
- **Cancellation and completion callback:** cancellation stops the remaining batch; close callback fires at most once and only after a non-cancelled batch with at least one success. Test in Task 2.

---

### Task 1: Multi-file selection

**Files:**
- Modify: `Sources/ShortcutApp/FinderSelectedFile.swift`
- Modify: `Tests/FinderSelectionChecks/main.swift`

**Interfaces:**
- `FinderSelectedFileProvider.selectedFileURLs() -> [URL]?`; its injected `selectionPaths: () -> [String]?` returns all Finder paths, and its AppleScript returns a list descriptor.
- Invalid Finder selections return `nil` as a whole; the coordinator integration consumes this array in Task 3.

- [x] **Step 1: Add failing Finder-selection checks.** Cover one and multiple valid files, paths with spaces/Unicode, no Finder query while Finder is not frontmost, and all-or-nothing rejection when any selected path is missing, unreadable, or a directory.
- [x] **Step 2: Run `FinderSelectionChecks` and confirm the new multi-selection assertions fail because the provider currently returns one URL.** RED: compile fails on the missing `selectionPaths:`/`selectedFileURLs()` API.
- [x] **Step 3: Implement list-returning AppleScript and validation in `FinderSelectedFileProvider`.** Preserve the existing single-file path behavior through a one-element array.
- [x] **Step 4: Run `FinderSelectionChecks`; require all provider checks to pass.**

### Task 2: Common formats and batch conversion

**Files:**
- Modify: `Sources/ShortcutApp/ConversionMenuModel.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`

**Interfaces:**
- `ConversionMenuModel.init(sourceURLs: [URL], service: FileConversionService = ...)` stores the batch and computes `destinations` as the sorted intersection of per-file service destinations.
- Expose `sourceURLs: [URL]`, `resultURLs: [URL]`, `processedCount: Int`, `failureMessages: [String]`, `batchSummary: String?`, and `currentFileIndex: Int?`; keep existing `isLoading`, `isConverting`, `progress`, and `onConversionSucceeded`.
- `choose(_:)` converts in order, maps determinate progress to overall batch progress, records each failure and continues, and invokes `onConversionSucceeded` once after a non-cancelled batch with at least one result.
- `cancel()` stops the current conversion and all remaining files; preserve completed results, report interruption, and do not invoke the close callback.

- [x] **Step 1: Extend the fixture provider and add failing model checks.** Verify common-target intersection, empty intersection, two sequential successful outputs, aggregate progress/completion callback once after all files, middle-file failure with later success and a named failure, all-failed callback suppression, and cancellation during a delayed second file retaining the first output and skipping later files.
- [x] **Step 2: Run the editor/model checks and confirm the batch assertions fail with the current single-source model.** RED: compilation failed on the missing `sourceURLs` initializer and batch properties.
- [x] **Step 3: Implement multi-source discovery and sequential batch state in `ConversionMenuModel`, reusing the existing service and preserving collision-safe output behavior.**
- [x] **Step 4: Run the editor/model checks and `ShortcutConversionChecks`; require the batch and existing conversion checks to pass.** GREEN: editor/model 32 PASS; conversion 39 PASS.

### Task 3: Overlay, summary, docs, and full verification

**Files:**
- Modify: `Sources/ShortcutApp/CircleConversionMenuView.swift`
- Modify: `Sources/ShortcutApp/ConversionOverlayController.swift`
- Modify: `Tests/ConversionActivationChecks/main.swift`
- Modify: `README.md`

**Interfaces:**
- The center preview presents one file as today or `doc.on.doc.fill` and the selected-file count for a batch.
- The status capsule shows current file/total while converting and a completion or interruption summary afterward; the existing target icon displays aggregate determinate progress.
- `ConversionOverlayCoordinator.init(selectedFileURLs:)` and `show(sourceURLs:)` route the validated array; `NSOpenPanel` allows multiple files and passes `panel.urls`.
- The existing coordinator close callback now fires once at batch completion; no user preference keys change.

- [x] **Step 1: Add failing activation checks for two selected files opening one visible overlay without an `NSOpenPanel`; keep the single-file assertion.**
- [x] **Step 2: Run `ConversionActivationChecks` and confirm the multi-file route fails because the coordinator accepts one URL.** RED: compilation failed on the missing `selectedFileURLs:` initializer.
- [x] **Step 3: Enable multiple selection in `NSOpenPanel` and route Finder/panel arrays through `show(sourceURLs:)`.**
- [x] **Step 4: Update the overlay to show single-file and batch states, including named failures and cancellation summary.**
- [x] **Step 5: Update README conversion instructions to document multi-selection and common-format filtering.**
- [x] **Step 6: Run `ShortcutCoreChecks`, `ShortcutConversionChecks`, `ShortcutEditorActionChecks`, `ShortcutOrderingChecks`, `SettingsShortcutEventChecks`, `ShortcutStatusBarIconChecks`, `FinderSelectionChecks`, and `ConversionActivationChecks`.**
- [x] **Step 7: Run `swift build --product ShortcutApp` and `./scripts/build-app.sh`; run both bundle checks and reopen `dist/ShortcutApp.app`.**

No Git commit step: this workspace has no Git metadata.
