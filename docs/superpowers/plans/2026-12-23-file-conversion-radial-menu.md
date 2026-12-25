# File Conversion and Radial Menu Implementation Plan

> Nota: piano storico della prima versione a spicchi, poi sostituita dal menu circolare flottante. La specifica vigente è `docs/superpowers/specs/2026-12-23-file-conversion-radial-menu-design.md`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `Converti file` shortcut that opens a system-themed radial format chooser, converts only supported pairs, and preserves the source.

**Architecture:** Persist the conversion action in `ShortcutCore`; keep Apple-framework conversion providers in a separate `ShortcutConversion` library so format discovery, output naming, progress, cancellation, and cleanup can be checked independently. The SwiftUI app routes the action to the ring menu. No third-party converter is downloaded, bundled, or invoked.

**Tech Stack:** Swift 6, SwiftUI, AppKit, UniformTypeIdentifiers, ImageIO, PDFKit, and AVFoundation.

**Spec:** `docs/superpowers/specs/2026-12-23-file-conversion-radial-menu-design.md`

## Global Constraints

- Minimum platform: macOS 14.
- Preserve decoding and behavior of saved actions other than the new conversion action.
- Never overwrite the source; create the converted copy beside it and choose a free name on collision.
- The ring uses system appearance, system accent, and native material; do not hard-code the highlighted color.
- One ring segment is highlighted at a time; choosing it starts conversion immediately; `Esc` cancels long work and removes partial output.
- Only advertise source/destination pairs implemented by public Apple APIs on macOS 14 or later; do not claim support for every format or codec.
- Do not support common archive conversions (ZIP, 7z, TAR, RAR) in this version. Any external converter requires a separate proposal.
- No Git metadata exists; do not add commit steps.

## Review Focus

- A saved conversion action must decode and validate only an existing regular file; existing action JSON must remain compatible.
- A source removed or unreadable after shortcut creation must fail without creating output.
- If the preferred output name already exists, conversion must choose another name and preserve both existing files.
- Cancellation, converter failure, or app interruption must not leave a partial output or alter the source.
- No command-line tools, network downloads, or third-party converter dependencies may be introduced.

---

### Task 1: Refresh the pre-code backup

**Files:**
- Update: `backup-non-toccare/pre-implementation-2026-12-23/`

**Interfaces:**
- Produces a snapshot matching the current pre-implementation workspace, excluding `.build` and the backup itself.

- [x] Refresh the dated snapshot from the current workspace, excluding itself and `.build`; verify it matches the workspace before any source file changes.
- [x] Confirm the implementation introduces no downloaded or bundled converter.

### Task 2: Persist and validate the conversion action

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`

**Interfaces:**
- Adds `ShortcutAction.convertFile(path: String)`.
- Keeps `ShortcutRunner` from opening the source file for this action; the app routes conversion actions to its UI.

- [x] Add failing checks for conversion-action encode/decode, search by selected path, persistence/reopen, and rejection of missing, relative, or directory paths.
- [x] Run `swift run ShortcutCoreChecks`; confirm the new checks fail for the missing action.
- [x] Add the `convertFile` coding case and validate that its path is absolute, exists, and identifies a regular file. Keep all existing action encodings unchanged.
- [x] Run `swift run ShortcutCoreChecks`; require all checks to pass.

### Task 3: Implement conversion discovery, safe output, and cancellation

**Files:**
- Modify: `Package.swift`
- Create: `Sources/ShortcutConversion/ConversionTarget.swift`
- Create: `Sources/ShortcutConversion/FileConversionService.swift`
- Create: `Sources/ShortcutConversion/NativeConversionProvider.swift`
- Create: `Tests/ShortcutConversionChecks/main.swift`

**Interfaces:**
- `ConversionTarget: Identifiable, Hashable, Sendable` stores `fileExtension: String`; `id` is the lowercased extension.
- `ConversionProgress: Equatable, Sendable` is `.indeterminate` or `.fraction(Double)`.
- `ConversionProvider: Sendable` exposes `destinations(for source: URL) async -> [ConversionTarget]` and `convert(_ source: URL, to target: ConversionTarget, outputURL: URL, progress: @escaping @Sendable (ConversionProgress) -> Void) async throws`; implementations use Apple frameworks only and do not require main-actor execution.
- `FileConversionService.init(providers: [any ConversionProvider])` combines provider destinations with `destinations(for:) async -> [ConversionTarget]` and runs `convert(_ source: URL, to target: ConversionTarget, progress: @escaping @Sendable (ConversionProgress) -> Void) async throws -> URL`.
- Cancellation is task cancellation; each provider checks cancellation at supported boundaries, cancels asynchronous Apple exports, and cleans temporary output.
- Outputs are staged in a private same-directory temporary file, then promoted to `<source-name>-converted.<ext>` or the first available numbered variant. The source and existing outputs are never overwritten.

- [x] Add failing service checks using fake providers for filtered destinations, safe collision naming, atomic output promotion, determinate/indeterminate progress, cancellation, and failure cleanup.
- [x] Run `swift run ShortcutConversionChecks`; confirm the checks fail because the service does not yet exist.
- [x] Add ImageIO, PDFKit/AppKit, and AVFoundation providers for explicitly tested source/destination pairs; do not add an archive provider.
- [x] Run `swift run ShortcutConversionChecks`; require all native provider, collision, cancellation, and cleanup checks to pass.

### Task 4: Add editor action and circular menu flow

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Sources/ShortcutApp/ShortcutOrdering.swift`
- Create: `Sources/ShortcutApp/ConversionMenuModel.swift`
- Create: `Sources/ShortcutApp/RadialConversionMenuView.swift`
- Create: `Sources/ShortcutApp/RadialMenuLayout.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`
- Modify: `Tests/ShortcutOrderingChecks/main.swift`

**Interfaces:**
- Adds `ShortcutActionChoice.convertFile`, titled `Converti file`, with a file-only `NSOpenPanel`.
- `ShortcutAppModel` owns `conversionMenu: ConversionMenuModel?` and routes `.convertFile(path:)` to `showConversionMenu(for:)`.
- `ConversionMenuModel` exposes `sourceURL`, `destinations`, `activeTarget`, `progress`, `errorMessage`, `choose(_:)`, and `cancel()`.
- `RadialConversionMenuView(model:onDismiss:)` renders the source preview, targets, active target, progress, and cancellation affordance.

- [x] Add failing editor and ordering checks for the new action, file-only target, conversion action creation, preservation of existing `openItem` behavior, and file-action grouping.
- [x] Run the editor and ordering checks; confirm they fail because the new action is absent from the editor and ordering switches.
- [x] Add the editor option, file picker, action summary, and conversion routing. The existing file-opening action remains unchanged.
- [x] Add the one-ring segmented menu with a transparent center over the source thumbnail, one active segment, system material/accent colors, and no title or confirmation button.
- [x] Bring the main window forward for a global hotkey, show progress in the active segment, and bind `Esc` to cancellation.
- [x] Run `swift run ShortcutCoreChecks`, `swift run ShortcutConversionChecks`, and the standalone editor action check used by the existing project; require all to pass.

### Task 5: Document native-only support and verify the app

**Files:**
- Modify: `README.md`

**Interfaces:**
- The README states that conversion uses Apple APIs only, describes the supported format families, and notes that common archive conversion is not included.

- [x] Update the README with the native-only conversion scope and archive limitation.
- [x] Run `swift run ShortcutCoreChecks`, `swift run ShortcutConversionChecks`, the standalone editor action check, and `swift build --product ShortcutApp`.
- [x] Run `./scripts/build-app.sh` in an isolated copy because `dist/ShortcutApp.app` already exists; smoke-test supported native conversions from each implemented provider family with the conversion checks.
- [x] Verify cancellation cleanup and source preservation with checks; verify the ring uses system material, semantic text, and accent values in code.
- [x] Visually capture the radial menu in light/dark and accent variants without reading or changing the user's existing shortcut store. Verified from an isolated temporary build (support directory and PNG fixture injected only in the temporary copy): light and dark captures show readable system material/semantic text; hover in the light capture shows the system accent highlight on TIFF.
