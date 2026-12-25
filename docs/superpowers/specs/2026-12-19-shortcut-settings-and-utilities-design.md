# Shortcut settings and utility features

## Intent

Make the existing macOS shortcut manager more convenient to operate without changing its one-action-per-shortcut model.

## Goals

- Open Settings from the app menu with `⌘;`, with a gear button as a discoverable alternative.
- Provide one functional preference: launch the app at login.
- Search saved shortcuts and delete one only after confirmation.

## Non-goals

- Multi-action workflows, categories, synchronization, or a redesigned visual identity.

## Constraints

- Keep the existing SwiftUI/AppKit host, local JSON store, and native macOS controls.
- Deletion must persist atomically and release its registered global hotkey.
- Preserve existing saved shortcuts and data format.
- Use the assert-based `ShortcutCoreChecks` executable because XCTest is unavailable in this toolchain.

## Approaches

1. Add only a keyboard shortcut to open an informational settings sheet: smallest, but not discoverable and has no useful preference.
2. Add a native app-menu command plus a toolbar gear, a compact Settings window with a login-item toggle, and search/delete in the existing list: chosen because it follows macOS conventions and adds focused daily-use capabilities.
3. Replace the app shell with a full settings framework and extend shortcuts to multi-action workflows: broader than requested and conflicts with the v1 model.

## Direction

Keep the current restrained native macOS look. Use an app-menu item for `⌘;`, a small Settings window, native form controls, inline list search, and a destructive delete action guarded by confirmation. Use `SMAppService.mainApp` for the login-item preference and report registration errors rather than silently changing the toggle.
