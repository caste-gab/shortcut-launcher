# Background menu-bar app Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Keep global shortcut actions running after the main window closes, with a menu-bar control and configurable Dock visibility.

**Architecture:** Keep `ShortcutAppModel` and its `GlobalHotKeyManager` alive when all windows close. Add an `NSStatusItem` menu for reopening the main window, opening settings, and quitting. Persist a `Mostra nel Dock` setting and map it to the app's regular/accessory activation policy.

**Tech Stack:** Swift, AppKit, SwiftUI, UserDefaults.

**Spec:** `docs/superpowers/specs/2026-12-20-background-menu-bar-design.md`

## Global Constraints

- Closing all windows must leave the app and global hotkeys running.
- The menu-bar item stays available with **Apri**, **Impostazioni**, and **Esci**.
- **Mostra nel Dock** defaults to on and controls Dock visibility only.
- Starting the app continues to show the main window; explicit **Esci** still terminates it.
- Keep the existing login-item preference unchanged.

## Review Focus

- Missing Dock preference defaults to visible; turning it off persists and selects accessory policy.
- Turning Dock visibility back on selects regular policy.
- Closing the last window does not terminate the process or unregister global hotkeys.
- The status menu can reopen the main window and settings, or explicitly quit.
- Dock-hidden launch still opens the main window and leaves the status menu usable.

---

### Task 1: Keep the shortcut app running in the menu bar

**Files:**
- Create: `Sources/ShortcutApp/BackgroundAppSupport.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutSettingsView.swift`
- Modify: `PRODUCT.md`
- Test: `Tests/SettingsShortcutEventChecks/main.swift`

**Interfaces:**
- `DockIconPreference.key: String`, `DockIconPreference.value(from: UserDefaults) -> Bool`, and `DockIconPreference.activationPolicy(showInDock: Bool) -> NSApplication.ActivationPolicy`.
- `makeBackgroundMenu(target: AnyObject, openMainAction: Selector, settingsAction: Selector) -> NSMenu`, with **Apri Shortcut Launcher**, **Impostazioni…**, and **Esci** items.

- [x] **Step 1: Add failing checks** for the menu items/actions, Dock preference default and persistence, and regular/accessory policy mapping.
- [x] **Step 2: Run the standalone Settings shortcut checks and confirm the new checks fail because the interfaces are absent.**
- [x] **Step 3: Implement the tested menu and Dock preference helpers in `BackgroundAppSupport.swift`.**
- [x] **Step 4: Add the status item, keep the app alive after the last window closes, support reopening from the status item and Dock, bind the Dock preference in Settings, and update product capability notes.**
- [x] **Step 5: Run the standalone checks, `swift run ShortcutCoreChecks`, `swift build`, and `./scripts/build-app.sh`; verify the built bundle's Info.plist.**
- [x] **Step 6: Review the final code against the spec and test the window-close/background flow if interactive UI access permits.**
