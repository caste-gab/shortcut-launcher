# Shortcut Launcher Icons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the approved B app icon and a crisp, centered keyboard-and-launch status-bar icon without changing menu behavior.

**Architecture:** Keep editable app-icon artwork in SVG and ship a compiled `.icns` copied into the app bundle by the existing build script. Put the small vector status-bar drawing in a focused AppKit helper and keep `ShortcutAppDelegate` responsible only for using it.

**Tech Stack:** Swift 6, AppKit, shell, standard macOS `sips`/`iconutil`.

**Spec:** `docs/superpowers/specs/2026-12-20-shortcut-launcher-icon-design.md`

## Global Constraints

- Preserve the macOS 14+ deployment target.
- Keep the menu, tooltip, accessibility description, and status-item actions working as before.
- Do not change the main-window toolbar, shortcut data, settings, or other UI.
- Add no dependencies and do not overwrite the existing `dist/ShortcutApp.app` during verification.

## Review Focus

- The icon can be missing, have the wrong plist name, or be an invalid file — the bundle check must verify the key, file type, and non-empty resource.
- The status-bar image can be non-template, incorrectly sized, or lose its accessible name — the helper test must assert template rendering, its 18×18 point size, and the `Shortcut Launcher` accessibility description.
- The new drawing can look off-center or too detailed at menu-bar size — visually inspect the built icon where native UI access permits.
- Status-item menu behavior can regress while changing its image — preserve its existing menu and actions; run the existing standalone settings/background-menu checks.

---

### Task 1: Bundle the app icon

**Files:**
- Create: `Assets/AppIcon.svg`
- Create: `Assets/AppIcon.icns`
- Create: `Tests/AppBundleIconChecks/main.sh`
- Modify: `scripts/build-app.sh`

**Interfaces:**
- Test usage: `sh Tests/AppBundleIconChecks/main.sh <ShortcutApp.app>`
- The built bundle must declare `CFBundleIconFile = AppIcon` (without extension) and contain `Contents/Resources/AppIcon.icns`.

- [x] **Step 1: Write the bundle check first.** Assert that the bundle plist names `AppIcon` without its extension and that `Contents/Resources/AppIcon.icns` exists and is non-empty.
- [x] **Step 2: Run the check against the current app bundle** and confirm the expected failure because the icon key/resource is not installed yet.
- [x] **Step 3: Create the approved B artwork and compile it to `Assets/AppIcon.icns`.** Keep the SVG source; use the standard macOS icon tooling for the compiled file.
- [x] **Step 4: Update `scripts/build-app.sh`** to copy `Assets/AppIcon.icns` into `Contents/Resources` and declare `CFBundleIconFile`.
- [x] **Step 5: Build to a temporary app bundle and run the bundle check.** Do not overwrite `dist/ShortcutApp.app`.

### Task 2: Sharpen and center the status-bar icon

**Files:**
- Create: `Sources/ShortcutApp/ShortcutStatusBarIcon.swift`
- Create: `Tests/ShortcutStatusBarIconChecks/main.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`

**Interfaces:**
- `ShortcutStatusBarIcon.makeTemplateImage() -> NSImage`
- The helper returns an 18×18-point template image with accessibility description `Shortcut Launcher`, a simplified keyboard outline, a few key marks, and a launch arrow.

- [x] **Step 1: Write the standalone helper check first.** Assert the returned image is a template, has an 18×18-point size, and has accessibility description `Shortcut Launcher`.
- [x] **Step 2: Compile with `-parse-as-library` and confirm it fails** because `ShortcutStatusBarIcon` is not implemented.
- [x] **Step 3: Implement the vector-drawn template image** in `ShortcutStatusBarIcon.swift`, with the keyboard and arrow centered inside its bounds.
- [x] **Step 4: Update `configureStatusItem()`** to use `ShortcutStatusBarIcon.makeTemplateImage()` and leave the existing tooltip and menu wiring intact.
- [x] **Step 5: Run `swiftc -parse-as-library -o "$TMPDIR/shortcut-status-icon-checks" Sources/ShortcutApp/ShortcutStatusBarIcon.swift Tests/ShortcutStatusBarIconChecks/main.swift && "$TMPDIR/shortcut-status-icon-checks"`.** Expected: all three assertions pass.

### Task 3: Verify the integrated change

**Files:** No additional files.

- [x] **Step 1: Run the core, Settings, editor, and status-icon checks, then `swift build`.** The standalone Settings command compiles `SettingsShortcutEvent.swift`, `BackgroundAppSupport.swift`, and `Tests/SettingsShortcutEventChecks/main.swift`; the editor command compiles `ShortcutCore.swift` as a temporary module and links `SettingsShortcutEvent.swift`, `ShortcutEditorView.swift`, and `Tests/ShortcutEditorActionChecks/main.swift`.
- [x] **Step 2: Build a release app bundle at a temporary path; run the bundle check and `plutil -lint` on its `Info.plist`.**
- [x] **Step 3: Inspect app icon and status glyph.** Exported artwork is valid. Native window inspection was unavailable; the Dock icon was subsequently confirmed after launching `dist/ShortcutApp.app`.
