# Per-area appearance customization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a global system/light/dark theme and per-area Liquid Glass, tint, and density controls.

**Architecture:** Store appearance choices as small `@AppStorage` values in `UserDefaults`. Use one reusable surface modifier for the shortcut cards, editor, and settings, with native Liquid Glass when available and SwiftUI materials as the macOS 14+ fallback.

**Tech Stack:** Swift, SwiftUI, AppKit, `@AppStorage`; no new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-20-appearance-customization-design.md`

## Global Constraints

- Preserve the app’s macOS 14+ support.
- Theme defaults to **Sistema**.
- Main shortcut cards, editor, and settings have independent glass, tint, and density settings.
- Default glass is balanced; default density is comfortable.
- Glass applies to surface backgrounds and cards, not text itself; contrast and readable controls take priority over transparency.
- Existing shortcut data, actions, launch-at-login, Dock behavior, and window flows remain unchanged.

## Review Focus

- Missing or invalid preference values use the documented defaults instead of making a surface unreadable.
- Changing theme updates both windows and the editor sheet without requiring an app restart.
- Changing one area’s glass, tint, or density does not change another area.
- macOS versions before 26 use materials and never evaluate unavailable Liquid Glass APIs.
- Light and dark themes keep text, controls, and shortcut labels readable over transparent surfaces.

---

### Task 1: Add appearance preferences and Settings controls

**Files:**
- Create: `Sources/ShortcutApp/AppearancePreferences.swift`
- Modify: `Sources/ShortcutApp/ShortcutSettingsView.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Tests/SettingsShortcutEventChecks/main.swift`

**Interfaces:**
- `ShortcutAppearanceTheme: String, CaseIterable, Identifiable` with `.system`, `.light`, `.dark` and `colorScheme: ColorScheme?`.
- `ShortcutGlassLevel: String, CaseIterable, Identifiable` with `.subtle`, `.balanced`, `.strong`.
- `ShortcutAppearanceTint: String, CaseIterable, Identifiable` with `.system`, `.blue`, `.purple`, `.teal`, `.orange`.
- `ShortcutSurfaceDensity: String, CaseIterable, Identifiable` with `.compact`, `.comfortable`.
- `ShortcutAppearanceArea: String, CaseIterable, Identifiable` with `.shortcuts`, `.editor`, `.settings`.
- `ShortcutAppearanceKeys.theme` and `glass(for:)`, `tint(for:)`, `density(for:)` return stable, distinct UserDefaults keys for each area.
- `resolveShortcutAppearanceValue<T: RawRepresentable>(_ rawValue: String?, default defaultValue: T) -> T`, constrained to string raw values, returns the fallback for a missing or invalid value.
- `ShortcutAppearanceControls` renders the global theme picker and three collapsed-by-default area groups backed by the Task 1 keys.

- [ ] **Step 1: Add failing standalone checks** asserting `.system` maps to no forced color scheme, `.light`/`.dark` map to their matching schemes, missing and invalid values fall back to `.system` or `.balanced`, all nine area keys are unique, and setting different glass/tint/density values for `.shortcuts` and `.editor` leaves `.settings` at its default.
- [ ] **Step 2: Run the Settings shortcut checks and confirm the new checks fail because the appearance interfaces are absent.**
- [ ] **Step 3: Implement the preference enums, keys, value resolver, and Settings controls in `AppearancePreferences.swift` and `ShortcutSettingsView.swift`.** Use a global theme picker and one collapsed-by-default disclosure group per area, each binding glass, tint, and density to its own keys.
- [ ] **Step 4: Apply the resolved theme to the home and Settings window roots with `.preferredColorScheme`; the editor sheet inherits the home window’s scheme.**
- [ ] **Step 5: Run the standalone Settings shortcut checks and `swift build`; confirm the preference assertions pass and both view roots compile.**

### Task 2: Apply per-area glass surfaces

**Files:**
- Create: `Sources/ShortcutApp/ShortcutAppearanceSurface.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutSettingsView.swift`

**Interfaces:**
- `View.shortcutAppearanceSurface(_ area: ShortcutAppearanceArea) -> some View` applies the stored glass, tint, and density for that area.

- [ ] **Step 1: Add a failing standalone check** asserting glass-level fallback opacity is bounded between 0 and 1 and increases from `.subtle` to `.balanced` to `.strong`.
- [ ] **Step 2: Run the standalone checks and confirm the mapping checks fail.**
- [ ] **Step 3: Implement the reusable surface modifier, using `glassEffect` behind `#available(macOS 26, *)` and SwiftUI materials as the macOS 14+ fallback.**
- [ ] **Step 4: Apply the modifier to the shortcut-card rows, editor surface, and Settings form; keep text and native controls readable.**
- [ ] **Step 5: Run the standalone Settings shortcut checks, `swift run ShortcutCoreChecks`, `swift build`, and `./scripts/build-app.sh`; validate the generated `Info.plist`.**
- [ ] **Step 6: Launch the app and inspect the main, editor, and Settings surfaces in light and dark themes if interactive UI access permits.**

**Workspace note:** The workspace currently has no Git metadata, so implementation and verification must run in place unless that changes.
