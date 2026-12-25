# Close-window shortcut

## Intent
Let users close the active window with the standard macOS `⌘W` shortcut.

## Scope
Add a native **Finestra → Chiudi finestra (⌘W)** menu item using `NSWindow.performClose(_:)`. Keep the existing behavior where closing the last window terminates the app. Do not change other shortcuts or window lifecycle behavior.

## Approaches
- **Native Window menu (chosen):** macOS routes `⌘W` to the active window and exposes the command in the menu.
- Manual key-event monitor: rejected because it duplicates native window behavior and intercepts keys globally within the app.

## Verification
Add a focused check for the menu item title, key equivalent, and Command modifier; run existing checks and build the app.
