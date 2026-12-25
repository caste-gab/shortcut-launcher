<p align="center">
  <img src="Assets/AppIcon.svg" width="112" alt="Shortcut Launcher icon">
</p>

<h1 align="center">Shortcut Launcher</h1>

<p align="center">
  A native macOS app that opens apps, websites, files, and small tools with a key combination.<br>
  Available in English, Italian, and Spanish.
</p>

<p align="center">
  <img src="docs/images/shortcuts.png" width="620" alt="The main window with a list of shortcuts and their hotkeys">
</p>

## What it does

You create a shortcut, give it a hotkey, and use it from any app. Seven actions are available:

| Action | What happens |
| --- | --- |
| **Open an app** | Starts the app you chose, or brings it to the front |
| **Open a website** | Opens an address in the default browser |
| **Open file/folder** | Opens a file or a folder on your Mac |
| **Open browser** | Opens the default browser |
| **Search apps and web** | Opens a Spotlight-like capsule that finds apps and searches the web |
| **Convert files** | Converts the files selected in the Finder to another format |
| **Terminal command** | Opens a small capsule to run commands |

There are four ways to run a shortcut: its hotkey, a click in the main window, the quick search, or the menu bar icon.

## Features

### Create a shortcut

<img src="docs/images/editor.png" width="420" alt="The editor with the seven actions and the hotkey">

Choose an action, then click the hotkey and press the combination you want. You can hold several modifiers together, such as `⌘⌥⌃P`.

You choose the name of shortcuts that open an app, a website, or a file. The other actions have a fixed name.

### Quick search

<img src="docs/images/quick-search.png" width="405" alt="The quick search capsule with a list of shortcuts">

Press `⌘⇧Space` anywhere to open a capsule at the pointer. Type part of a name, pick a shortcut with `↑` and `↓`, and press `Return` to run it. You can change the hotkey in Settings.

### Search apps and web

<img src="docs/images/search.png" width="405" alt="The search capsule showing two apps and a web search">

While you type, the capsule lists up to five matching apps, followed by a web search. `Return` opens the highlighted result.

- Apps are found by the start of any word in their name, in every language you use on your Mac. System apps such as the Finder are included.
- The web search uses Google, DuckDuckGo, Bing, Ecosia, Brave Search, or Qwant. You choose which in Settings.

### Convert files

<img src="docs/images/convert.png" width="405" alt="The conversion menu with the available formats around a file name">

Select one or more files in the Finder and press the hotkey. The menu shows only the formats that work for all of them. If nothing is selected, the app asks you to choose the files.

- **Images:** PNG, JPEG, TIFF, GIF, HEIC, and BMP. Rotated photos are straightened.
- **Documents:** Markdown to PDF, PDF to text, and text documents to TXT, RTF, or HTML.
- **Audio and video:** the formats macOS can convert by itself, such as WAV to M4A.

The result is saved next to the original, and nothing is overwritten. GPS position, names, comments, and serial numbers are not copied from photos and videos. ZIP, 7z, TAR, and RAR archives are not supported.

### Terminal command

<img src="docs/images/terminal.png" width="425" alt="The Terminal capsule with three commands and their output">

Write a command and read its output in the same capsule. The session goes on: the folder is remembered after `cd`, and the previous commands stay visible until you close it.

- `⌘.` stops the running command. `Esc` closes the capsule, and `clear` empties it.
- Closing the capsule does not stop a command: the result appears when it ends.
- Each command runs in its own shell with your user's permissions, so variables and aliases do not carry over. Interactive programs such as `sudo`, `vim`, or `python3` are not supported.

### Settings

<img src="docs/images/settings.png" width="420" alt="The settings window">

Choose the language, the search engine, the quick search hotkey, and the size of the Terminal capsule. The app can open at login, stay out of the Dock, and import or export your shortcuts as a JSON file.

Importing adds shortcuts without replacing the ones you have. Exported files contain the full paths of your apps and files, so check them before you share them.

## Install

You need macOS 14 or later and Swift 6 (Xcode or its Command Line Tools).

```bash
./scripts/build-app.sh
open dist/ShortcutApp.app
```

The app is not signed with an Apple developer account. If you copy it to another Mac, macOS blocks it the first time: allow it in **System Settings → Privacy & Security**.

To use your own bundle identifier, create `scripts/local.env`, which Git ignores:

```bash
BUNDLE_ID=com.yourname.shortcutlauncher
```

macOS ties settings and permissions to this identifier, so keep the same one between builds.

## Privacy

- Everything stays on your Mac, in `~/Library/Application Support/ShortcutLauncherV2/shortcuts.json` and in the preferences of the app. There are no accounts and no analytics.
- A web search is sent to the search engine you chose, through your browser, only when you open that result.
- Searches, the list of apps, and Terminal commands are not saved.
- The first conversion asks for permission to read the selection in the Finder.

## Good to know

- Hotkeys work while the app is open, even with all its windows closed.
- If a shortcut uses the same hotkey as the quick search, the shortcut wins.
- After you change the language, the panels drawn by macOS follow it from the next launch.

## Development

The app uses SwiftUI and AppKit, with no third-party dependencies.

| Folder | Content |
| --- | --- |
| `Sources/ShortcutApp` | Windows, capsules, hotkeys, and settings |
| `Sources/ShortcutCore` | Shortcuts, storage, Terminal commands, and languages |
| `Sources/ShortcutConversion` | File conversion |
| `Resources` | Translations, one folder for each language |
| `Tests` | Checks for single parts of the interface |

Run the main checks:

```bash
swift run ShortcutCoreChecks
```

```bash
swift run ShortcutConversionChecks
```

```bash
swift run LocalizationChecks
```

### Translations

The texts in the code are in Italian and are also the keys of the `Localizable.strings` files. Every text the user can read goes through the `tr()` function. `LocalizationChecks` fails when a text is not translated, a translation is missing, or a value such as a file name is left out.
