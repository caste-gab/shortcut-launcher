# Additional shortcut actions

## Intent
Let a shortcut do more than launch an app or website, while keeping setup native and simple.

## Design
Add two single-action choices: open an existing local file or folder with its default macOS handler, and copy user-entered text to the clipboard. Show both as selectable editor cards; choose file/folder through `NSOpenPanel`. Preserve existing app and website choices.

## Approaches
1. Add only file/folder opening: smallest, but adds just one new capability.
2. Add file/folder opening and clipboard copy: two common, bounded actions that complement the current launcher. **Chosen** to satisfy the request without introducing command execution.
3. Add shell commands: flexible, but can run destructive instructions and exceeds the request.

## Constraints and compatibility
- Keep SwiftUI/AppKit, local JSON storage, and the one-action-per-shortcut model.
- Add tagged Codable cases without changing existing tags or stored values.
- Validate file/folder paths and reject empty clipboard actions before saving.
- Keep clipboard writing in the app target behind an injected runner closure so core checks can verify execution without AppKit.
- Update editor, list summaries/search, empty-state copy, and core checks.

## Data handling
Copied text is stored in the existing local JSON file so the shortcut survives relaunch; the list summary does not display its contents. Running that shortcut replaces the current clipboard with the saved text.

## Non-goals
Shell scripts, multi-action workflows, additional dependencies, or changing existing saved shortcuts.
