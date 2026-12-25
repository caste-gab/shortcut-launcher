# Close-window shortcut Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the active app window with `⌘W`.

**Architecture:** Add a native Window menu item using `NSWindow.performClose(_:)` and the Command-W key equivalent. Keep current last-window termination behavior unchanged.

**Tech Stack:** Swift, AppKit, existing standalone shortcut checks.

**Spec:** `docs/superpowers/specs/2026-12-20-window-close-shortcut-design.md`

## Global Constraints

- Use the native macOS window close action.
- Closing the last window continues to terminate the app.
- Do not add a manual key-event monitor or change other shortcuts.

## Review Focus

- Menu item title, key, and modifier must be `Chiudi finestra`, `w`, and Command.
- Its action must be `NSWindow.performClose(_:)` with no fixed window target, so the active window receives it.
- The new menu item must be part of the main menu's Window menu.
- Closing a secondary window must not change the existing main-window lifecycle.
- Closing the last window must preserve the existing app-termination policy.

---

### Task 1: Add native close-window menu command

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/SettingsShortcutEvent.swift`
- Test: `Tests/SettingsShortcutEventChecks/main.swift`

**Interfaces:**
- Produce a Window-menu factory returning an `NSMenu` with a `Chiudi finestra` item whose action is `NSWindow.performClose(_:)`, key equivalent is `w`, modifier is Command, and target is nil.

- [x] **Step 1: Write a failing Window-menu check** asserting the menu title and close item title, action, key equivalent, modifier mask, and nil target.
- [x] **Step 2: Run the standalone Settings shortcut checks and confirm the new assertion fails.**
- [x] **Step 3: Add the tested menu to the main menu in `ShortcutAppDelegate.configureMainMenu()` and register it as `NSApplication.windowsMenu`.**
- [x] **Step 4: Run the standalone checks, `swift run ShortcutCoreChecks`, `swift build`, and `./scripts/build-app.sh`.**
