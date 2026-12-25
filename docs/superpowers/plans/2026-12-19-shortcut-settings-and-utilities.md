# Shortcut Settings and Utilities Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a native Settings window opened by `⌘;`, a launch-at-login preference, shortcut search, and safe deletion.

**Architecture:** Keep persistence and search matching in `ShortcutCore`; let `ShortcutAppModel` coordinate list state and hotkey registration. Add the Settings command through the existing AppKit delegate, with a gear button and a small SwiftUI Settings window.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Foundation, Carbon, macOS 14.

**Spec:** `docs/superpowers/specs/2026-12-19-shortcut-settings-and-utilities-design.md`

## Global Constraints

- Preserve the local JSON schema and atomic writes.
- Use `SMAppService.mainApp` for launch-at-login registration; report errors and keep the displayed toggle synchronized with the service status.
- Keep the existing one-action-per-shortcut model and native macOS visual style.
- Run the existing assert-based checks; XCTest is unavailable in this toolchain.
- Add no dependencies.

## Review Focus

- Deleting one shortcut must persist, leave other shortcuts intact, and unregister only its hotkey.
- Deleting an unknown ID or failing to save must not silently mutate the in-memory list.
- Search must be case-insensitive, ignore surrounding query whitespace, and match both names and targets.
- If login-item registration fails or requires approval, do not show the toggle as enabled; surface the system error or approval state.
- `⌘;` must open Settings and must not be captured as a user hotkey while the editor is recording.

---

### Task 1: Core deletion and search matching

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Produces `ShortcutStore.delete(id: UUID) throws`.
- Produces `ShortcutDefinition.matches(searchTerm: String) -> Bool`.

- [x] Add checks that deletion survives reopening the store, preserves unrelated entries, and rejects an unknown ID.
- [x] Add checks that search matches names and app/website targets without case sensitivity, treats whitespace-only input as no filter, and rejects a non-match.
- [x] Run `swift run ShortcutCoreChecks`; confirm the new behavior fails before implementation.
- [x] Implement deletion through the existing atomic `save` path and add the small matching method.
- [x] Run `swift run ShortcutCoreChecks`; confirm all checks pass.

### Task 2: Settings state and native command

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Create: `Sources/ShortcutApp/SettingsShortcutEvent.swift`
- Create: `Sources/ShortcutApp/ShortcutSettingsView.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Create: `Tests/SettingsShortcutEventChecks/main.swift`

**Interfaces:**
- `ShortcutAppModel.setLaunchAtLogin(_ enabled: Bool)` registers or unregisters `SMAppService.mainApp` and refreshes the displayed status.
- `ShortcutHomeView` receives an `openSettings` closure.
- `ShortcutAppDelegate` retains and raises one reusable Settings window.

- [x] Add `⌘;` as an AppKit app-menu item targeting `ShortcutAppDelegate`; add an equivalent gear button to the main toolbar.
- [x] Add a Settings window with a toggle for launching at login, backed by `SMAppService.mainApp`.
- [x] Surface registration failures in Settings and restore the toggle to the service's actual status.
- [x] Recognize the layout-resolved `⌘;` event and pass it through hotkey recording.
- [x] Refresh launch-at-login status when the app becomes active after a possible System Settings change.
- [x] Compile and run the standalone settings-shortcut event checks for Italian and US keyboard events.
- [x] Replace the action picker with native rectangular icon buttons for app and website choices.
- [x] Verify `swift build` compiles the menu, window, settings form, and login-item handling.

### Task 3: Search and safe deletion in the shortcut list

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `.impeccable/surfaces/sources-shortcutapp-shortcutapp-swift.md`
- Modify: `PRODUCT.md`

**Interfaces:**
- `ShortcutAppModel.filteredShortcuts` uses `ShortcutDefinition.matches(searchTerm:)`.
- `ShortcutAppModel.delete(_ shortcut: ShortcutDefinition)` persists and refreshes the list, then unregisters only the deleted shortcut's hotkey.

- [x] Add a native searchable field and a clear no-results state to the existing list.
- [x] Add a destructive row action with confirmation; keep the list and registered hotkeys unchanged if persistence fails.
- [x] Update product context and the existing surface brief to document native macOS controls, Settings access, launch-at-login, search, and deletion.
- [x] Verify the core checks, full build, app bundle build, and `Info.plist` validity.
- [x] Inspect the rendered main window and Settings window; confirm the visible controls and empty/no-results states.
