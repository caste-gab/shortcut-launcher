# Keep shortcuts active in the background

## Intent
Keep registered global shortcuts available after the user closes the app's windows with `⌘W`.

## Scope
Closing the last window leaves the app running. An always-visible macOS menu-bar item offers **Apri**, **Impostazioni**, and **Esci**. Settings includes **Mostra nel Dock**, default on; turning it off hides the app from the Dock while the menu-bar item and global shortcuts remain active. Starting the app continues to show its main window.

The explicit **Esci** command still terminates the app. The Dock preference changes visibility only, not whether the app runs in the background.

## Approaches
- **Native `NSStatusItem` and activation policy (chosen):** use the status item to reopen or quit, and regular/accessory policy for Dock visibility.
- Keep only a Dock icon after closing: rejected because a menu-bar background presence is required.
- Manual global key monitoring or a separate helper process: rejected because Carbon hotkeys already remain registered with the running app.

## Constraints
- Keep the existing global-hotkey manager alive after windows close.
- Preserve the current launch behavior and login-item preference.
- Keep the Dock icon visible by default for compatibility.

## Verification
Check the menu-bar commands, persisted Dock preference and activation policy; run existing tests and build the app.
