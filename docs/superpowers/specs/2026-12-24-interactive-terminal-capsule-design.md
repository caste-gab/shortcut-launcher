# Interactive Terminal Capsule

## Intent

Let a shortcut open a compact command capsule instead of requiring a command to be configured in the shortcut editor. The user types a command, presses Return, and sees the result replace the input in the same floating capsule.

## Approaches

- **Chosen — one stateful floating capsule:** input → running → output. Reuses the existing floating panel and output queue, so command entry and its result feel like one interaction.
- A separate prompt window followed by a result toast was rejected because it breaks the “same capsule” transition and creates two pieces of UI.
- Keeping the command in the shortcut editor was rejected because it conflicts with the requested flow.

## Interaction

- Activating a Terminal action from the list or hotkey opens a focused, empty input capsule at the existing lower-right screen position.
- Return submits a nonblank command. The typed command disappears immediately, a running state appears, and the existing `/bin/zsh -lc` runner executes it off the UI thread from the user’s home directory.
- Completion replaces the running state with stdout, stderr, and exit status. Output remains visible for 8 seconds and uses the existing FIFO queue and 10-result bound. Closing the capsule dismisses it; Escape closes an idle input capsule.
- Captured output ends when the top-level zsh process exits; detached child processes must not keep the capsule stuck in running.
- Blank input stays in the input state with a visible validation message. A process-launch error is shown inside the capsule.

## Visual direction

- Adapt the provided dark, translucent Apple capsule reference without copying its voice controls: broad capsule silhouette, terminal symbol, large monospaced input, a circular Return/run affordance, subtle light outline, and restrained glass/shadow depth.
- The result state may grow taller for readable output while keeping the same dark material, corner treatment, and inset. Raise the output and status typography from the current tiny caption sizes and keep long output scrollable/selectable.
- Use native SwiftUI typography, material, and SF Symbols; avoid a new design system or third-party dependency.

## Data and compatibility

- New Terminal actions do not persist a user-entered command; the existing encoded value remains an empty string for compatibility with the current action format.
- A command saved by an older V2 build is preserved as the initial editable text in the new capsule; it is never auto-executed. Editing an existing action keeps that draft unless the user replaces it in the capsule.
- Imported terminal values are likewise drafts. The import preview must say they will not run until the user presses Return.
- `TerminalCommandRunner` continues rejecting blank commands at its execution boundary.

## Scope and verification

- Update editor affordance, action summary, activation routing, capsule state, import warning, README, and targeted checks. Keep unrelated shortcut actions and V1 untouched.
- Check input → running → output, blank-input recovery, legacy draft behavior, output queue/dismissal, readable long output, and a release app build.
