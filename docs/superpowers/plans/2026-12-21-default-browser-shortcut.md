# Default Browser Shortcut Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an editor action that launches the current system-default HTTPS browser without a URL.

**Architecture:** Add a no-payload `ShortcutAction.openDefaultBrowser` and a dedicated injectable callback to `ShortcutRunner`, leaving the core independent from AppKit. The macOS app resolves the current HTTPS handler through `NSWorkspace`; the editor offers the action without a target field, and type-ordering groups it with apps.

**Tech Stack:** Swift 6, SwiftUI, AppKit, ShortcutCore.

**Spec:** `docs/superpowers/specs/2026-12-21-default-browser-shortcut-design.md`

## Global Constraints

- The action avvia l’app configurata dal sistema per gli URL HTTPS; il browser decide se mostrare una nuova scheda, la pagina iniziale o la finestra già aperta secondo le proprie impostazioni.
- Non apre `about:blank`, non sceglie un browser specifico e non modifica il comportamento esistente di **Apri sito**.
- Nell’editor, l’azione non mostra un campo URL; nome e hotkey restano obbligatori.
- Nel ciclo **tipo di azione**, **Apri browser** viene raggruppato sotto **App**, perché avvia un’applicazione.
- Se macOS non trova o non riesce ad avviare un gestore HTTPS, l’azione segnala l’errore usando il percorso già esistente.
- No dependencies; keep `ShortcutCore` independent from AppKit. This workspace has no Git metadata, so do not add commit steps.

## Review Focus

- Existing JSON could break when decoding now expects a new case — retain literal legacy application and website decode checks.
- New browser actions could accidentally require a `value` or fail store validation — assert type-only JSON round-trips and create/reopen a browser shortcut.
- Default-browser launch can fail silently — assert a false injected callback becomes `ShortcutError.couldNotOpen`.
- Editor could still require an invisible target — assert a named browser action with an empty target can save.
- Browser action could be omitted from search or type ordering — assert it matches by name only and stays in the App group in original group order.

---

### Task 1: Core browser action and runner

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Add `ShortcutAction.openDefaultBrowser` with no associated value.
- Add `ShortcutRunner.init(openURL:openDefaultBrowser:)`, where `openDefaultBrowser` is `@escaping () -> Bool` and defaults to `{ false }` for source compatibility.
- `ShortcutRunner.run(_:)` invokes that callback for `.openDefaultBrowser`; a false result throws `ShortcutError.couldNotOpen`.

- [x] **Step 1: Add failing Core checks.** Decode `{"type":"openDefaultBrowser"}`, assert re-encoding contains only `type`, assert a decoded browser shortcut matches its name but not a nonexistent target, and create/reopen it through `ShortcutStore`; keep the existing legacy-decode checks.
- [x] **Step 2: Run `swift run ShortcutCoreChecks`.** Expected: runtime failure because `ShortcutStore.validate` rejects the no-target browser action.
- [x] **Step 3: Implement the no-payload action, backward-compatible Codable handling, name-only search matching, and store validation that accepts this no-target action in `ShortcutCore.swift`.**
- [x] **Step 4: Run `swift run ShortcutCoreChecks`.** Expected: all action persistence/search checks pass.
- [x] **Step 5: Add runner checks using the decoded browser action.** Assert the injected callback is invoked and a false callback throws `ShortcutError.couldNotOpen`.
- [x] **Step 6: Run `swift run ShortcutCoreChecks`.** Expected: compilation fails because the runner callback parameter is not implemented yet.
- [x] **Step 7: Add the optional `openDefaultBrowser` callback and dispatch in `ShortcutRunner.run(_:)`; run `swift run ShortcutCoreChecks` again.** Expected: all core checks pass.

### Task 2: Editor and macOS integration

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Sources/ShortcutApp/ShortcutOrdering.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`
- Modify: `Tests/ShortcutOrderingChecks/main.swift`

**Interfaces:**
- Consumes: `ShortcutAction.openDefaultBrowser` and `ShortcutRunner.init(openURL:openDefaultBrowser:)` from Task 1.
- Add `ShortcutActionChoice.browser`, displayed as **Apri browser**.
- In the app, resolve an HTTPS handler with `NSWorkspace.shared.urlForApplication(toOpen:)` and open the resulting app URL with `NSWorkspace.shared.open(_:)`.
- Browser actions have no editor target and sort with `.openApplication` under App.

- [x] **Step 1: Add failing editor and ordering checks first.** Assert browser is a fourth action choice, saves with a name and empty target, produces `.openDefaultBrowser`, and remains in the App group in saved order.
- [x] **Step 2: Run the editor and ordering standalone checks.** Compile `ShortcutEditorView.swift` with `SettingsShortcutEvent.swift` and `ShortcutEditorActionChecks/main.swift`; compile `ShortcutOrdering.swift` with `ShortcutOrderingChecks/main.swift`, linking the `ShortcutCore` module from `$TMPDIR`. Expected: both checks fail because the browser choice/action is not integrated.
- [x] **Step 3: Add the browser choice and hide target input for it; update editor model validation, action summaries, and type ordering.**
- [x] **Step 4: Wire the runner callback to the current HTTPS handler in `ShortcutAppModel`.** Return false when no handler is found or the app cannot be opened, preserving the existing error path.
- [x] **Step 5: Run the checks and build.** Run the Task 2 editor and ordering standalone checks, compile/run `SettingsShortcutEvent.swift` with `BackgroundAppSupport.swift` and `SettingsShortcutEventChecks/main.swift`, compile/run `ShortcutStatusBarIcon.swift` with `ShortcutStatusBarIconChecks/main.swift`, then run `swift run ShortcutCoreChecks` and `swift build`. Expected: all checks pass and the app compiles.
- [x] **Step 6: Run `./scripts/build-app.sh` to refresh `dist/ShortcutApp.app`; confirm through the editor check and target-field conditions that “Apri browser” has no URL field.** The app’s main window was captured; interactive editor capture was unavailable because macOS denied UI scripting.
