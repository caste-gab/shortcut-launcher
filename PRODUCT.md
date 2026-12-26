# Product

<!-- impeccable:product-schema 1 -->

## Platform

Aqua

## Stack

SwiftUI and Swift; this native stack was chosen over a Rust/Swift bridge or Python.

## Users

A Mac user who wants to launch common apps and websites quickly.

## Product Purpose

Create, edit, and run keyboard shortcuts that open an application, website, local file, or folder. Success means setting up a shortcut quickly and running its action from the app or its hotkey.

## Positioning

No distinct market positioning has been established.

## Operating Context

The app starts with no predefined shortcuts and guides the user to create the first one. Saved shortcuts can be run by clicking them in the app or using their assigned hotkeys.

## Capabilities and Constraints

- Shortcuts can open an application, an HTTP/HTTPS website, or a local file or folder, and convert files using formats supported by macOS APIs.
- File conversion never overwrites the source and does not bundle third-party converters; common archive conversion is not included.
- Each shortcut has a name, one action, and a hotkey. Actions without an app, site, or file to choose (open the browser, search the web, convert files, Terminal command) have a fixed name that cannot be changed. A shortcut has one action; the action "Open several things" holds a list of apps, sites, files, and folders, and never a command, because shortcuts can be imported from a file made by someone else.
- The hotkey of an app (or of the default browser) hides it when it is already in front with a window. Only the hotkey does this, not a click in a list, and it can be turned off in Settings.
- Hotkeys are assumed to work globally while another app is active.
- Closing all windows leaves the app running from the menu bar, with its hotkeys still registered.
- Settings can control Dock visibility and enable launching the app at login; Dock visibility is on by default.
- Settings are split into four pages (General, Appearance, Search, Updates), and the window takes the height of each page. A notification or menu item about a new version opens the Updates page.
- One size, from 80% to 200%, applies to every floating capsule: quick search, Magic search, Terminal, and the conversion menu. A capsule never grows beyond the screen. The windows of the app keep their size.
- Settings open with `⌘,`.
- Saved shortcuts can be searched and deleted with confirmation.
- The app is available in English, Italian, and Spanish. It follows macOS unless the user chooses a language in Settings; the change is immediate.
- The search action opens a Spotlight-like capsule at the pointer. While typing it lists matching installed apps, then a web search that opens in the default browser with the search engine chosen in Settings.
- The search capsule also lists the matching shortcuts, in one list with the apps (five at most). A keyword chosen by the user sends the rest of the text to a site: `yt gatti` searches YouTube. The keywords are edited in Settings; only http and https addresses are accepted.
- It converts units offline (`10 km in miglia`), with exact factors and names in the three languages. Currencies are left out because they need a connection.
- The search capsule starts timers (`timer 10 min pasta`), lists the running ones with the time left when the user types `timer`, and removes them with ✕ or `⌘⌫`. Return on a running timer never removes it. Timers survive closing and updating the app; the next one counts down in the menu bar. A timer that ends rings for a minute and shows a capsule at the top of the screen, which does not take the keyboard and stays until the user stops it or starts it again. They can be turned off in Settings, where the user also chooses the sound among the alert sounds of the Mac (Glass at first), or none.
- A search that starts with `"` saves a note (`"comprare il latte`), like `!` for files. Closed quotation marks (`"frase esatta"`) stay a web search for the exact words. Notes are the lines that start with `- ` in one text file of the user, chosen in Settings and shared with other apps: the app never touches the rest of it, refuses files that are not UTF-8, and reads it only when the user writes about notes. The mark alone lists the last six and the file; Return copies a note, ✕ or `⌘⌫` removes it, and a removed one can be put back until the app closes. If a note cannot be saved, the capsule stays open with its text.
- In the conversion menu, images have two more choices: a smaller copy (longest side of 2048, 1280, 640, 320, or 160 pixels: the three largest that make the image smaller) and one PDF with a page for each image. Like the conversions, they never touch the original and leave out location, names, and serial numbers.
- The same capsule calculates while the user types (operations, powers, roots, percentages, trigonometry in degrees or, with pi, in radians, logarithms, factorials) and copies the result with Return. A search that starts with `!` lists only files and folders, by any part of their name, from the home folder of the user down. The app reads the names itself and keeps them in memory, because the Spotlight index misses many files. Both are switches in the settings of the action: calculations start on, files start off because macOS asks for permission.
- In the search capsule, `⌘` with Return or a click shows an app or a file in the Finder instead of opening it. The height of the search capsules follows the results, their width never changes.
- A quick search opens at the pointer with its own global hotkey (`⌘⇧Space`, changeable in Settings) and runs the chosen shortcut.
- The menu bar menu lists the saved shortcuts with their hotkeys and runs them without opening the window.
- Shortcuts are stored locally on the Mac.
- The app looks for new versions in the releases of the public GitHub repository: every day, week (default), or month, or never. It announces a new version once with a notification and in the menu bar menu, and installs it only when the user clicks Update in Settings. It installs a file only when its SHA-256 fingerprint, version, and signature are right.

## Brand Commitments

SwiftUI for a modern macOS-native interface; the app stays simple, customizable, and efficient.

Every screen shares the look of the Terminal capsule: black capsules in any system theme, rows with a round icon, and solid white only for the main action or the current choice. The shared pieces live in `Sources/ShortcutApp/CapsuleDesign.swift`; system dialogs and file panels stay native.

The user chooses how colorful the app is: all dark (how the app starts), a color for each kind of thing on dark windows, or windows with the bright backgrounds of the website. The five colors are the ones of the website. Capsules that open over the desktop stay black in every look, because they must be readable on any picture. Text on a bright window is black, with a contrast of at least 4.5:1.

Movement is small and never makes the user wait: capsules pop in, the keys of a hotkey go down while they are held, the ring of a timer empties, and its alert shakes when it rings. One switch turns it off, and so does Reduce Motion in macOS.

## Evidence on Hand

No existing app, brand assets, or product data were provided.

## Product Principles

- Keep creating and running shortcuts direct.
- Prefer native macOS behavior and controls.
- Add action types only when a concrete need is established.
