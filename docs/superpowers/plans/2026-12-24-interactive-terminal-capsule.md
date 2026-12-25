# Interactive Terminal Capsule Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Terminal action’s editor command field with a focused capsule that runs on Return and transitions to readable output.

**Architecture:** Keep the existing action encoding and runner. New actions persist an empty command draft; old stored values become editable prompt defaults, never automatic execution. A single capsule coordinator owns input/running/output state and the existing bounded FIFO result queue.

**Tech Stack:** Swift 6, SwiftUI, AppKit, existing `ShortcutCore` and terminal runner.

**Spec:** `docs/superpowers/specs/2026-12-24-interactive-terminal-capsule-design.md`

## Global Constraints

- Keep V2 bundle identifier `com.example.shortcutlauncher.v2` and Application Support directory `ShortcutLauncherV2`.
- Run submitted terminal commands with `/bin/zsh -lc` from the user's home directory, off the UI thread.
- Drain stdout and stderr independently; stop capture at the top-level shell's exit so inherited child pipes cannot hold the capsule in running state.
- Reject blank commands at the runner boundary; do not persist new user-entered command text.
- Preserve older saved command text as a draft and never auto-execute it.
- Keep each captured stream capped at 1 MiB and the result queue capped at 10.
- Keep the 8-second result dismissal, JSON transfer safety, V1 isolation, macOS 14+, Swift 6, and no new dependencies.
- Use the native dark translucent capsule direction shown in the user reference; input text is 26 pt monospaced and output text is 16 pt monospaced.

## Review Focus

- Return on blank or whitespace-only input must keep the capsule open, show validation, and never start a process.
- A saved/imported legacy command must prefill the capsule and remain unexecuted until explicit Return.
- While one command runs, repeated shortcut activation must not create overlapping prompt panels or lose output.
- Nonzero exit, stderr-only output, empty output, launch failure, and output truncation must all remain legible in the result state.
- Queue overflow must preserve the 10-result bound and disclose dropped outputs in the next visible result.
- A background child that inherits stdout/stderr must not keep the top-level command capsule stuck in running.

---

### Task 1: Make Terminal actions interactive in the editor

**Files:**
- Modify: `Sources/ShortcutCore/ShortcutCore.swift`
- Modify: `Sources/ShortcutCoreChecks/main.swift`
- Modify: `Sources/ShortcutApp/ShortcutEditorView.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`
- Modify: `Tests/ShortcutEditorActionChecks/main.swift`

**Interfaces:**
- Keep `ShortcutAction.runTerminalCommand(command: String)` and its current JSON shape for compatibility.
- `ShortcutEditorModel.action` returns `.runTerminalCommand(command: "")` for a new terminal action; `canSave` allows this action with no target text.
- An existing nonempty command remains available as a draft value for the prompt.

- [x] **Step 1: Write failing core and editor checks**

Assert an empty terminal draft can be stored/reopened, the runner still rejects blank input, the editor saves a terminal action without a command field, and an existing command remains available as a legacy draft.

- [x] **Step 2: Run the core and editor checks**

Expected: the empty-action persistence/editor assertions fail before implementation.

- [x] **Step 3: Update validation and editor affordance**

Allow an empty action draft in `ShortcutStore`, keep nonblank validation in `TerminalCommandRunner`, remove the command `TextEditor`, and show a short explanation that activation opens the input capsule. Hide stored command text in the shortcut list summary.

- [x] **Step 4: Run core/editor/order checks**

Expected: all assertions pass; existing nonterminal actions and legacy terminal JSON still decode.

---

### Task 2: Build the input → running → output capsule

**Files:**
- Modify: `Sources/ShortcutApp/TerminalOutputToast.swift`
- Modify: `Tests/TerminalOutputToastChecks/main.swift`

**Interfaces:**
- `TerminalCapsuleState: Equatable` has `.input(errorMessage: String?)`, `.running`, `.output(TerminalCommandResult, droppedResultCount: Int)`, and `.failure(String)`.
- `TerminalCommandCapsuleModel` exposes editable `command`, `state`, `submit()`, `showOutput(_:droppedResultCount:)`, and `showFailure(_:)`.
- `TerminalCommandCapsuleCoordinator.prompt(initialCommand:onSubmit:)`, `.show(_:)`, `.showFailure(_:)`, and `.dismissCurrent()` own the key panel, FIFO results, and 8-second result timer.
- A valid `submit()` transitions to `.running` before invoking the callback; a blank submit remains `.input` with a visible error.

- [x] **Step 1: Add failing capsule state checks**

Assert a legacy draft appears in input, blank submission does not call the runner, valid Return submits the exact command and removes input by entering `.running`, a second prompt activation reuses the active panel, completion replaces it with nonzero/stderr-only, empty or truncated output or a launch error, and a background child cannot hold the shell result open.

- [x] **Step 2: Run capsule checks and verify RED**

Expected: compilation fails because the capsule state/model API is missing.

- [x] **Step 3: Implement the capsule model, key panel, and native SwiftUI states**

Use the same panel for input, running, and output. Input is a 700×104-point dark material capsule with 26 pt monospaced text, terminal and Return controls, visible focus, and Escape/close dismissal. Output expands to 700×270 points, uses a selectable, scrollable 16 pt monospaced AppKit text view that wraps long unbroken lines, exposes status and exit code, and retains the truncation/drop notices.

- [x] **Step 4: Run capsule and toast checks**

Expected: state transitions, FIFO cap/eviction, dropped-count disclosure on the next output, manual dismissal, and 8-second auto-dismiss all pass.

---

### Task 3: Route activation and update import/help text

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/TerminalCommandImportConfirmation.swift`
- Modify: `Tests/TerminalCommandImportConfirmationChecks/main.swift`
- Modify: `README.md`

**Interfaces:**
- Activating a terminal shortcut calls `terminalCapsule.prompt(initialCommand:onSubmit:)`; the runner starts only after submit.
- Runner completion calls `terminalCapsule.show(_:)`; process-launch failure calls `showFailure(_:)`.
- Import confirmation says imported command text is only a prefilled draft and runs only after Return.

- [x] **Step 1: Update failing import-copy checks**

Assert the warning distinguishes a prefilled draft from automatic execution and retains the bounded five-command/200-character preview.

- [x] **Step 2: Run import confirmation checks and verify RED**

Expected: the old automatic-execution warning fails.

- [x] **Step 3: Route list/hotkey activation through the capsule**

Keep `/bin/zsh -lc` execution detached from the main actor; if a second shortcut fires while input/running is active, focus the existing capsule rather than creating a second command panel.

- [x] **Step 4: Update confirmation copy and README**

Document typing in the capsule, Return submission, legacy draft behavior, output visibility, queue, and 1 MiB-per-stream cap.

- [x] **Step 5: Run app, import, editor, and capsule checks**

Expected: all checks pass and `swift build --product ShortcutApp` succeeds.

---

### Task 4: Visual verification and final V2 build

- [x] Run `swift run ShortcutCoreChecks` and `swift run ShortcutConversionChecks`.
- [x] Verify the runner returns at top-level zsh exit even when a background child inherits stdout/stderr, while preserving concurrent capture and the 1 MiB per-stream cap.
- [x] Run standalone editor, ordering, settings, status icon, Finder, conversion activation, import confirmation, and capsule checks.
- [x] Inspect input, running, output, error, and long unbroken output states at the shipped size; confirm text readability and focus.
- [x] Run `swift build --product ShortcutApp` and `./scripts/build-app.sh`.
- [x] Verify `com.example.shortcutlauncher.v2`, AppIcon packaging, and Automation usage text.
- [x] Skip the web-only Impeccable detector for this native SwiftUI surface; record that it has no native verdict.
