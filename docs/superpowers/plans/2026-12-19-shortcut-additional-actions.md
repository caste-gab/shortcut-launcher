# Additional Shortcut Actions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add “Apri file o cartella” and “Copia testo” as shortcut actions.

**Architecture:** Extend the existing tagged `ShortcutAction` enum and injected `ShortcutRunner` in `ShortcutCore`; keep AppKit clipboard writing in `ShortcutApp`. Extend the current editor cards, picker, list summary, and search rather than adding new layers.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Foundation; existing assert-based `ShortcutCoreChecks`.

**Spec:** `docs/superpowers/specs/2026-12-19-shortcut-additional-actions-design.md`

## Global Constraints

- Keep SwiftUI/AppKit, local JSON storage, and the one-action-per-shortcut model.
- Add tagged Codable cases without changing existing tags or stored values.
- Validate file/folder paths and reject empty clipboard actions before saving.
- Keep clipboard writing in the app target behind an injected runner closure so core checks can verify execution without AppKit.
- Store copied text in the existing local JSON; do not display its contents in the shortcut list. Running it replaces the current clipboard.
- Do not add shell execution or dependencies.

## Review Focus

- Existing saved application and website action tags still decode and run — cover with the existing create/reopen and runner checks.
- A missing or relative file/folder path is rejected without saving — add core validation checks.
- Empty clipboard text is rejected while whitespace and multiline text remain intact — add core validation and runner checks.
- A failed clipboard writer reports an error — add a runner check with a writer returning `false`.
- Search and editor switching continue to work for all four choices — cover core search for new target types and compile the editor integration.
- Clipboard data remains local and hidden from list summaries, while search can match the saved text — verify the summary branch and core search assertion.
- A selected file path ending in whitespace remains exact — add a standalone editor-model check.

---

### Task 1: Core action model and execution

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Add `ShortcutAction.openItem(path: String)` and `ShortcutAction.copyText(text: String)`.
- Change `ShortcutRunner.init` to accept `openURL: (URL) -> Bool` and `copyText: (String) -> Bool`.
- Keep JSON tagged values for the existing cases unchanged; use `openItem` and `copyText` for new tags.

- [x] **Step 1: Write failing checks** for existing-action decoding, file/folder persistence and execution, invalid relative/missing paths, clipboard round-trip/search, empty clipboard rejection, whitespace/multiline text preservation, and a clipboard writer returning `false`.
- [x] **Step 2: Run `swift run ShortcutCoreChecks` and confirm it fails to compile because the new action cases and runner callback are missing.**
- [x] **Step 3: Implement the two Codable cases, file/folder existence validation, clipboard non-empty validation, search matching, and runner dispatch. Return `ShortcutError.couldNotCopy` if the clipboard callback returns `false`.**
- [x] **Step 4: Run `swift run ShortcutCoreChecks`; expect all checks to pass, including the existing application and website cases.**

### Task 2: Editor and macOS integration

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `PRODUCT.md`
- Modify: `.impeccable/surfaces/sources-shortcutapp-shortcutapp-swift.md`
- Test: `Tests/ShortcutEditorActionChecks/main.swift`

**Interfaces:**
- Add editor choices for file/folder and clipboard, mapped to the Task 1 action cases.
- Configure the app’s `ShortcutRunner` clipboard callback to write a string to `NSPasteboard.general`.

- [x] **Step 1: Add the two choices to the editor card grid; add an unrestricted file/folder `NSOpenPanel`, a multiline text field, and preserve clipboard text verbatim.**
- [x] **Step 2: Wire clipboard execution through `NSPasteboard`, add non-content-leaking list summaries, include action targets in search, and update the empty-state/product copy.**
- [x] **Step 3: Run `swift build`; expect the app and core checks to compile without changing stored legacy action tags.**
- [x] **Step 4: Run `swift run ShortcutCoreChecks` and `./scripts/build-app.sh`; expect all core checks to pass and the app bundle to be created.**

### Final review fixes

- [x] Add literal legacy JSON fixtures for both app and website tags, and prove both decode and run.
- [x] Preserve the exact selected file path in `ShortcutEditorModel.action`; standalone editor-model check fails before the fix and passes after.
- [x] Tell users that clipboard text is saved locally and replaces current clipboard contents when run.
