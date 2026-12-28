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

The first time, an introduction covers the screen, shows the search by letting the user press its keys, and offers four shortcuts, none of which is created without the user's yes at the end. Without them the app has no shortcuts and guides the user to create the first one. Saved shortcuts can be run by clicking them in the app or using their assigned hotkeys.

## Capabilities and Constraints

- Shortcuts can open an application, an HTTP/HTTPS website, or a local file or folder, and convert files using formats supported by macOS APIs.
- File conversion never overwrites the source and does not bundle third-party converters; common archive conversion is not included.
- Each shortcut has a name, one action, and a hotkey. Actions without an app, site, or file to choose (open the browser, search the web, convert files, music, Terminal command) have a fixed name that cannot be changed. A shortcut has one action; the action "Open several things" holds a list of apps, sites, files, and folders, and never a command, because shortcuts can be imported from a file made by someone else.
- The hotkey of an app (or of the default browser) hides it when it is already in front with a window. Only the hotkey does this, not a click in a list, and it can be turned off in Settings.
- Hotkeys are assumed to work globally while another app is active.
- Closing all windows leaves the app running from the menu bar, with its hotkeys still registered.
- Settings can control Dock visibility and enable launching the app at login; Dock visibility is on by default.
- Settings are split into four pages (General, Appearance, Search, Updates), and the window takes the height of each page. A notification or menu item about a new version opens the Updates page.
- In the Terminal capsule `↑` and `↓` bring back the last 200 commands, also those of earlier sessions. They stay in memory until the app quits and are never written on the disk, because a command can contain a password.
- One size, from 80% to 200%, applies to every floating capsule: quick search, Magic search, Terminal, and the conversion menu. A capsule never grows beyond the screen. The windows of the app keep their size.
- Settings open with `⌘,`.
- The introduction opens by itself only after a first installation, and comes back until it is finished or skipped. It can be seen again from Settings. `Esc` always skips it and creates nothing. Its keyboard has the layout and the language of the user's own, and follows them if they change. Its music is original, calculated by a script of the project; it is silent when the user is listening to something else, uses VoiceOver, goes to another app, or leaves the Mac. With Reduce Motion nothing falls or turns.
- "Start over" in Settings asks for a confirmation, moves the folder of the app (shortcuts and notes) to the Trash, clears settings, timers, and reminders, stops opening at login, and quits. A notes folder chosen by the user is never touched. If the Trash refuses, nothing changes.
- Saved shortcuts can be searched and deleted with confirmation. A bar offers a deleted one back for ten seconds, and `⌘Z` does until the app quits: it returns to its place, unless its hotkey has gone to another one. The user drags the shortcuts to choose their order, which is also the one of the menu bar menu and of the quick search. Dragging in a sorted list starts from what is on the screen; while searching nothing moves. `⌘Z` also undoes a move, and VoiceOver has two actions in place of dragging.
- The app is available in English, Italian, and Spanish. It follows macOS unless the user chooses a language in Settings; the change is immediate.
- The search action opens a Spotlight-like capsule at the pointer. While typing it lists matching installed apps, then a web search that opens in the default browser with the search engine chosen in Settings.
- The search capsule also lists the matching shortcuts, in one list with the apps (five at most). A keyword chosen by the user sends the rest of the text to a site: `yt gatti` searches YouTube. The keywords are edited in Settings; only http and https addresses are accepted.
- In that list the exact name comes first, then what the user opens more from the capsule. The start of a name counts ten times as much as another word of it, so `s` finds Safari before Visual Studio Code. Only a number and a date for each thing are saved, on the Mac; the number halves every month, and what is not opened any more is forgotten.
- An address (`apple.com`, `localhost:3000`) opens the site, after an app with that name. macOS says which names are sites, so `README.md` is a search. It is https, unless the user writes http or the address is in the local network. Nothing but http and https is opened.
- `quit`, `chiudi`, or `cerrar` lists the open apps, the one in front first, and closes the chosen one as its own Quit command does. The Finder, this app, and the parts of macOS are left out. Without an open app with that name it is an ordinary search.
- `lock`, `sleep`, `dark mode`, `light mode`, and `empty trash` do what they say; `battery`, `disk`, and `ip` say how the Mac is; `mac` lists them all, starting from what changes nothing. The words are in the three languages, whatever the one of the app, and with other words after them they are an ordinary search. The Trash waits for a second Return, a moment after the first, because nothing can undo it. Locking and the theme use functions that macOS does not promise to the apps: when one is missing the app says what to do instead. The public address of the network is not shown, because only an outside service knows it. One switch in Settings turns all this off, with `quit`.
- It converts units offline (`10 km in miglia`), with exact factors and names in the three languages. Currencies are left out because they need a connection.
- The search capsule starts timers (`timer 10 min pasta`), lists the running ones with the time left when the user types `timer`, and removes them with ✕ or `⌘⌫`. Return on a running timer never removes it. Timers survive closing and updating the app; the next one counts down in the menu bar. A timer that ends rings for a minute and shows a capsule at the top of the screen, which does not take the keyboard and stays until the user stops it or starts it again. They can be turned off in Settings, where the user also chooses the sound among the alert sounds of the Mac (Glass at first), or none.
- `awake 2 hours`, `sveglio 2 ore`, or `despierto 2 horas` keeps the Mac and its screen on for that time. It is a timer that does not ring: it is in the list of the timers and in the menu bar, survives closing the app, and is off when the timers are off. There is one at a time. With other words after it, it is an ordinary search. The lid and the Sleep command still work.
- A search that starts with `"` saves a note (`"comprare il latte`), like `!` for files. Closed quotation marks (`"frase esatta"`) stay a web search for the exact words. Each note is a Markdown file in a folder that the user can choose in Settings and share with other apps; the first line gives the file its name, which does not change later. The mark alone lists the last six and the folder, and words after it also find the older ones. Return or a click opens a note in the capsule itself, which grows around the same place; `⌘Return` copies it, ✕ or `⌘⌫` moves it to the Trash, and these keys are only for the list. A removed note can be put back until the app closes. The note looks as Markdown means: the marks at the start of a line are never seen, those around some words only while the cursor is there. It saves by itself, stays open while the user is in another app, and Esc goes back to the list, with the same search and the same note chosen. If another app changed the same note, both versions are kept; a note left empty goes to the Trash with its last words. If a note cannot be saved, its text stays on the screen.
- A note that says when (`"chiamare Anna alle 18`, `domani alle 9`, `tra 20 minuti`, `lunedì alle 10`, `5 gennaio`) offers a reminder. The words can be in English, Italian, or Spanish, whatever the language of the app: people write notes in their own language, not in that of their Mac. With an hour the reminder is the first row, and the note alone the second; with only a day it is the other way round, at 9:00. An hour without a day is the next time the clock says it, never between midnight and 6:00 unless it is written so. What repeats (`ogni lunedì`) or lasts (`dalle 9 alle 18`) is not a reminder. The row always shows the day and the hour understood. Reminders wait with the timers, but do not count in the menu bar; they ring in the same capsule, with ten more minutes in place of starting again. A note has one reminder, which goes and comes back with it.
- Pictures dragged or pasted in a note are copied in the `images` folder beside it and written as Markdown on a line of their own; the path is relative, so the folder can move. Pictures of the web are only links: the app never loads them. A removed note leaves its pictures, because another note may use them. A note is exported as a PDF by printing the editor itself, in black on white, and the name of the user is not written in the file.
- `music`, `musica`, or `música` alone shows what is playing in any app, two rows tall, with its progress and three buttons. Return pauses, the arrows change track, `⌘` with the arrows moves by ten seconds, `⌘Return` opens the app. The Music action opens the same capsule, also when the word is off in Settings. macOS tells what is playing only to its own programs, so `osascript` asks once a second, only while the capsule is about music; the commands go straight from the app. It uses a private framework: without an answer the capsule says so, and nothing else changes. macOS does not give the cover, so there is the icon of the app.
- `?` alone lists what the capsule can do, with an example that works for each thing. Return writes only the mark, or the whole example when there is nothing to complete. What is off is not listed, except the files, which lead to Settings. It never has more than the ten rows that are in sight: something new shares the row of something similar.
- Return on a file, or a click, shows its preview; `⌘L`, or the hotkey chosen in Settings, opens it in its app, and a folder opens in the Finder at once. The row says none of these keys: the guide does. The preview opens in the capsule itself, like a note, and closes with the capsule when the user goes elsewhere. The app draws PDFs and pictures itself, as wide as the capsule: macOS would draw them in another program, which does not feel the scrolling while the app is not active.
- In the conversion menu, images have two more choices: a smaller copy (longest side of 2048, 1280, 640, 320, or 160 pixels: the three largest that make the image smaller) and one PDF with a page for each image. Like the conversions, they never touch the original and leave out location, names, and serial numbers.
- The same capsule calculates while the user types (operations, powers, roots, percentages, trigonometry in degrees or, with pi, in radians, logarithms, factorials) and copies the result with Return. A search that starts with `!` lists only files and folders, by any part of their name, from the home folder of the user down. The app reads the names itself and keeps them in memory, because the Spotlight index misses many files. Both are switches in the settings of the action: calculations start on, files start off because macOS asks for permission.
- In the search capsule, `⌘` with Return or a click shows an app or a file in the Finder instead of opening it. The height of the search capsules follows the results, their width never changes.
- A quick search opens at the pointer with its own global hotkey (`⌘⇧Space`, changeable in Settings) and runs the chosen shortcut.
- The menu bar menu lists the saved shortcuts with their hotkeys and runs them without opening the window.
- Shortcuts are stored locally on the Mac.
- The app looks for new versions in the releases of the public GitHub repository: every day, week (default), or month, or never. It announces a new version once with a notification and in the menu bar menu, and installs it only when the user clicks Update in Settings. It installs a file only when its SHA-256 fingerprint and version are right and it is signed with the update key, whose private half is only in the Keychain of whoever publishes. A new version without that signature is not even announced.
- The app is signed with the hardened runtime, so other programs cannot load code in it.
- Before an import the user sees everything in the file: each hotkey as it is on this keyboard, each path and address, and each command until its end, with hidden signs written out. Shortcuts on keys that macOS or every app needs are left out.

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
