<h1 align="center">
  <img src="Assets/AppIcon.svg" width="80" alt=""><br>
  Shortcut Launcher
</h1>

<p align="center">
  A native macOS app that opens apps, websites, files, and small tools with a key combination.
</p>

<p align="center">
  <a href="https://github.com/caste-gab/shortcut-launcher/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://caste-gab.github.io/shortcut-launcher-site/">Website</a>
  &nbsp;·&nbsp;
  <a href="#build-it-yourself">Build it yourself</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/hero.webp">
    <img src="docs/images/hero.gif" width="830" alt="Press the keys. It opens. The keys Command, Shift, and Space go down one after the other, and the quick search appears with a list of shortcuts">
  </picture>
</p>

## Install

You need macOS 14 or later and a Mac with Apple silicon (M1 or later).

1. Download the zip file from the [latest release](https://github.com/caste-gab/shortcut-launcher/releases/latest) and open it.
2. Move **Shortcut Launcher** to your Applications folder and open it.
3. macOS says it cannot check the app. This is expected: close the message without moving the app to the Trash.
4. Go to **System Settings → Privacy & Security**, scroll down to the message about Shortcut Launcher, and choose **Open Anyway**.
5. Confirm. From then on the app opens normally.

The first time, a short introduction with music covers the screen: keys fall on your desktop, you press two of them, and they become the search. Then you try it on a keyboard that follows yours, in the layout and language you use, and choose your first shortcuts. `Esc` skips it, and the speaker button turns off the music.

<img src="docs/images/introduction.webp" width="830" alt="Two moments of the introduction. Press the keys: Option and Space, large, among many small keys. Now it is your turn: the search capsule with the text sa, and a keyboard with the key A pressed">

### Why does macOS block it?

Apple checks only the apps of developers who pay for a yearly membership. Shortcut Launcher is a free, open source project and does not pay for it, so macOS cannot tell who made the app and warns you. The warning does not mean that something harmful was found.

You do not have to take it on trust: all the code is in this repository, and you can [build the app yourself](#build-it-yourself).

The app is in English, Italian, and Spanish, and follows the language of your Mac.

## What a shortcut can do

Each shortcut has a hotkey and one of these actions:

| Action | What happens |
| --- | --- |
| **Open an app** | Starts the app, or brings it to the front |
| **Open a website** | Opens an address in your default browser |
| **Open file/folder** | Opens a file or a folder on your Mac |
| [**Open several things**](#open-several-things) | Opens apps, websites, files, and folders together |
| **Open browser** | Opens your default browser |
| [**Magic search**](#magic-search) | Finds apps, shortcuts, and files, opens websites, calculates, converts units, starts timers, saves notes and reminders, controls the music and the Mac, and searches the web |
| [**Convert files**](#convert-files) | Changes the format of the files selected in the Finder, makes images smaller, and joins them in a PDF |
| [**Music**](#magic-search) | Shows what is playing on your Mac, to pause it or change track |
| [**Terminal command**](#terminal-command) | Opens a small capsule to run commands |

Run a shortcut with its hotkey, from the quick search, from the menu bar icon, or with a click in the main window.

## Features

### Create a shortcut

<img src="docs/images/create.webp" width="830" alt="The main window with seven shortcuts, and the editor of a shortcut that opens an app, a website, and a folder together">

Click **+**, choose an action, then click the hotkey and press the combination you want. You can hold several modifiers together, such as `⌘⌥⌃P`.

The hotkey that opens an app also hides it: press it once and the app comes to the front, press it again and it goes away. You can turn this off in Settings.

Drag a shortcut up or down to put the list in the order you want. The menu bar and the quick search follow it too. If you delete one by mistake, click **Undo** at the bottom of the window, or press `⌘Z`: it comes back in its place.

### Open several things

One shortcut can prepare everything you need: choose **Open several things**, then add apps, websites, files, and folders. A shortcut named *Work* could open Mail, your calendar, and the folder of a project with one hotkey. If something is missing, the rest opens anyway and the app tells you what did not.

### Quick search

Press `⌘⇧Space` in any app to open the quick search at the pointer. Type part of a name, choose with `↑` and `↓`, and press `Return`. You can change this hotkey in Settings.

### Magic search

Type `?` to see everything it can do, with an example for each thing. Press `Return` on one to start writing it.

<img src="docs/images/guide.webp" width="830" alt="The search capsule with a question mark, which lists ten things it can do, and the capsule grown to show a PDF">

<img src="docs/images/search.webp" width="830" alt="The search capsule with the text cal, two matching apps, and a web search">

Type a few letters to see up to five matching apps and shortcuts, followed by a web search. Apps are found in every language you use on your Mac, and system apps such as the Finder are included. What you open most from here comes first: the app counts it only on your Mac.

The web search uses Google, DuckDuckGo, Bing, Ecosia, Brave Search, or Qwant. You choose which in Settings.

Hold `⌘` while you press `Return` or click to show an app or a file in the Finder instead of opening it.

**Open a website.** Type its address, such as `apple.com` or `localhost:3000`, and press `Return`.

**Search a website.** Start with a keyword to search a website directly: `yt cats` looks for cats on YouTube. `yt`, `wiki`, and `maps` are ready to use, and you can change them or add your own in Settings. To add a website, search for `%s` on it and copy the address of the results page.

**Calculations.** Type a calculation to see its result, and press `Return` to copy it.

<img src="docs/images/calculate.gif" width="830" alt="Math? Just type it. The search capsule shows 10 for √(9+16)*2 and 12 for 15% of 80, and Return copies the result">

| Type | To get |
| --- | --- |
| `12*8`, `(2+3)/4`, `2^10`, `10 mod 3` | The usual operations and powers |
| `√16`, `∛27`, `root(32; 5)` | Square, cube, and other roots |
| `15% of 80`, `200+10%` | Percentages |
| `sin(30)`, `cos(pi/2)`, `atan(1)` | Trigonometry, in degrees, or in radians when the angle contains `pi` |
| `ln(e)`, `log(1000)`, `log(8; 2)`, `5!`, `2pi` | Logarithms, factorials, and constants |

Decimals follow the format of your Mac, such as `2,5` or `2.5`.

**Units.** Type an amount and the unit you want, such as `10 km to miles`, `70 kg in lb`, `30 c in f`, or `100 km/h in mph`. It works without a connection for length, weight, temperature, volume, area, speed, time, data, energy, power, pressure, and angles, with names in English, Italian, and Spanish. Cups, spoons, pints, and gallons are the American ones. Currencies are not included.

**Timers.** Type `timer 10 min pasta` and press `Return` to start one: the name is optional, and `timer 10`, `timer 1h30`, and `timer 5:30` work too. Type `timer` alone to see all of them counting down, each with a ring that empties, and remove one with its ✕ or with `⌘⌫`. The time left of the next one is also in the menu bar. When a timer ends it rings for a minute, and a capsule at the top of the screen lets you stop it or start it again. You choose the sound in Settings: one of those of macOS, one you added to `~/Library/Sounds`, or none.

**Keep the Mac awake.** Type `awake 2 hours` and press `Return`: the Mac and its screen stay on for that time, then everything goes back to normal without a sound. It counts down with the timers, also in the menu bar, and you can stop it with its ✕ or with `⌘⌫`. Type `awake` alone to see how long is left. A new time takes the place of the one before.

**Quit an app.** Type `quit` and a few letters of its name, such as `quit cal`, and press `Return`. Type `quit` alone to see all the apps that are open, with the one you are using first. An app with something to save still asks you.

**Control the Mac.** Type one of these and press `Return`, or type `mac` to see them all:

| Type | To |
| --- | --- |
| `lock` | Lock the screen |
| `sleep` | Put the Mac to sleep |
| `dark mode`, `light mode` | Change the theme of macOS |
| `empty trash` | Empty the Trash, after you press `Return` a second time |
| `battery` | See how much is left, and for how long |
| `disk` | See how much space is free |
| `ip` | See the address of your Mac in the network, and copy it |

<img src="docs/images/mac.webp" width="830" alt="The search capsule with the word mac, which shows the battery, the free space, the address, and the commands, and the capsule with the word quit, which lists the open apps">

**Music.** Type `music` to see what is playing, in any app: a song, a podcast, or a video, also in the browser. The **Music** action opens it at once with its hotkey, and there are buttons too:

| Press | To |
| --- | --- |
| `Return` | Pause, or play again |
| `←` and `→` | Go to the track before or after |
| `⌘←` and `⌘→` | Go 10 seconds back or forward |
| `⌘Return` | Open the app that is playing |

<img src="docs/images/music.webp" width="830" alt="The search capsule with the word music, which shows Clair de lune by Claude Debussy, its progress, and the buttons to pause it and change track">

What the arrows do depends on that app: some videos have nothing before or after.

**Notes.** Start with `"` and write what to remember, such as `"buy milk`, then press `Return` to save it. Type `"` alone to see the last ones, or `"` and a few words to find an older one:

| Press | To |
| --- | --- |
| `Return` or click | Open the note: the capsule grows, and you write in it |
| `⌘Return` or `⌘` and click | Copy it |
| `⌘⌫` or ✕ | Move it to the Trash, with a row to put it back |

<img src="docs/images/note.webp" width="830" alt="The search capsule grown to show the note Trip to Lisbon, with a title, a list of things to do, and a quote, and the capsule of a reminder that says call Anna">

You write in Markdown and see how it looks: `# ` becomes a title, `- ` a list, `- [ ] ` a box to tick with a click, `**bold**` bold text. The marks around a few words come back while the cursor is there, so you can change them. `Return` goes on with a list, `Tab` moves an item inside the one above, and `⌘` with a click opens a link.

There is nothing to save: it happens by itself. An open note stays over the other apps while you look at them, and `Esc` brings back the list as it was.

**Pictures.** Drag a picture into an open note, or paste it with `⌘V`, also one of the screen you have just copied. It is copied in the `images` folder beside the notes, and written in the note as Markdown does, so other apps see it too. Put the cursor after a picture and press Delete to remove it from the note.

**PDF.** The arrow at the top of an open note saves it as a PDF, with the same look in black on white, pictures included.

Each note is a Markdown file (`.md`), which you can also open with other apps. In Settings you can choose the folder, for example one that syncs with your phone or that you use with another notes app. If you close the quotation marks, as in `"exact words"`, it is still a web search.

**Reminders.** Write when in a note, such as `"call Anna at 6 pm`, `"dentist on Monday at 10`, `"visit January 5 at 9 am`, or `"cake in 20 minutes`, and press `Return`: the note is saved, and at that time the app rings and shows it at the top of the screen, where you can stop it or ask for 10 more minutes. The row says the day and the hour it understood; the one below saves the note alone. You can write it in English, Italian, or Spanish, whatever the language of the app. The notes that are about to ring come first in the list, and an open note shows its reminder, with a ✕ to remove it.

**Files and folders.** Turn them on in Settings, then start with `!` to look only for files: `!report july` finds `Report_2026_July.pdf`. The search covers your whole home folder, and any part of the name is enough. Add the name of a folder to narrow it down, such as `!readme website`. The capsule shows ten files at a time, with the folder they are in. macOS asks for permission to see Documents, Desktop, and Downloads.

Press `Return` or click a file to look at it without opening it: the capsule grows and shows it. Scroll, or press Space and `⇧Space`, to see all of a long one, and use `↑` and `↓` for the other files. `⌘L` opens the file in its app (you can choose another hotkey in Settings), `⌘Return` shows it in the Finder, and `Esc` goes back to the list. Folders open in the Finder.

### Convert files

<img src="docs/images/convert.webp" width="830" alt="The conversion menu around the photo Vacation.png, with five image formats, Resize, and PDF">

Select one or more files in the Finder and press the hotkey. The menu shows only the formats that work for all of them. If nothing is selected, the app asks you to choose the files.

| Files | Formats |
| --- | --- |
| **Images** | PNG, JPEG, TIFF, GIF, HEIC, and BMP. Rotated photos are straightened |
| **Documents** | Markdown to PDF, PDF to text, and between TXT, RTF, and HTML |
| **Audio and video** | The formats macOS can convert by itself, such as WAV to M4A |

**Smaller images.** With images, choose **Resize** and then the longest side, from 2048 down to 160 pixels. The format stays the same, and images that are already smaller are left alone.

**One PDF from many images.** Select the images and choose **One PDF**. Each image becomes a page, in the order of the file names.

The new file is saved next to the original, and nothing is overwritten. GPS position, names, comments, and serial numbers are not copied from photos and videos.

### Terminal command

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/terminal.webp">
  <img src="docs/images/terminal.gif" width="830" alt="A Terminal anywhere. The capsule runs cd Projects, ls, and cat Notes.md, and shows their output">
</picture>

Write a command and read its output in the same capsule. It stays in the folder you moved to with `cd`, and your earlier commands stay visible until you close it.

- `↑` and `↓` bring back the commands you have already run, also in an earlier capsule. The app forgets them when you quit it, and never writes them on the disk.
- `⌘.` stops the running command, `clear` empties the capsule, and `Esc` closes it.
- If you close the capsule while a command is running, the command goes on and its result appears when it ends.

### Settings

Press `⌘,` to open them. They have four pages:

| Page | What you choose |
| --- | --- |
| **General** | The Dock icon, opening at login, the hotkey that hides an app, the language, your shortcuts in a JSON file, to export or import without replacing the ones you have, the introduction, to see it again, and **Start over** |
| **Appearance** | The colors (all dark at first, colorful icons only, or colorful windows), the animations, one size for the search, Terminal, and conversion, from 80% to 200%, and whether the conversion menu stays open |
| **Search** | The quick search hotkey, the search engine, what the search finds, the hotkey that opens a file in its app, the sound of the timers and reminders, the folder of the notes, and the keywords |
| **Updates** | How often to look for a new version, and the button to install it |

**Start over** takes the app back to when you installed it: it asks first, moves your shortcuts and notes to the Trash, clears the settings, the timers, and the reminders, and quits. Notes in a folder you chose stay where they are.

### Colors and animations

<img src="docs/images/looks.webp" width="830" alt="The main window in three looks: all dark, dark with colorful icons, and black capsules on a light blue window">

The app starts all dark. In the **Appearance** page of Settings you can give each kind of action its own color, or fill the windows with color too.

Capsules appear with a small bounce, the keys go down while you record a hotkey, and the capsule of a timer shakes when it rings. You can turn these animations off in the same page, and they stay off when your Mac reduces motion.

### Updates

The app looks for a new version every day, week, or month, or only when you ask, and sends a notification when it finds one. To install it, open the **Updates** page of Settings and click **Update**: the app downloads the new version from this page, checks that the file is signed with the key of whoever makes the app, replaces itself, and opens again. Your shortcuts and settings stay.

## Good to know

- The introduction starts without music if you are already listening to something or use VoiceOver. It opens by itself only after a first installation, not after an update.
- To take back what **Start over** removed, quit the app and move the folder `ShortcutLauncherV2` from the Trash to `~/Library/Application Support`. The permissions you gave in macOS stay as they are.
- Hotkeys work while the app is open, even with all its windows closed.
- After an update, macOS can ask again for the permissions to read the selection in the Finder and to see your folders.
- If a shortcut and the quick search have the same hotkey, the shortcut wins.
- `awake` stops the Mac from sleeping by itself. It still sleeps if you close the lid or choose Sleep, and it uses more battery.
- The first time you empty the Trash, macOS asks whether the app can use the Finder. The Finder can also ask you to confirm, if its own warning is on.
- macOS has no official way for an app to lock the screen or to change the theme, so an update of macOS could stop these two. The rest would work as before.
- Timers and reminders ring while the app is open and the Mac is awake. One that ends in the meantime rings as soon as you open the app or wake the Mac.
- macOS 27 also uses `⌘⇧Space`, to ask Siri about what is on the screen. If Siri opens instead of the quick search, choose another hotkey for it in Settings.
- macOS has no official way to know what other apps are playing, so an update of macOS could stop this part of the app. The rest would work as before.
- Versions up to 0.9.1 cannot read your shortcuts while one of them has the Music action. Delete it before you go back to an older version.
- Versions up to 0.3.1 cannot read your shortcuts while one of them opens several things. Delete it before you go back to an older version.
- Before it adds the shortcuts of a file, the app lists everything they open or run, with their hotkeys. It leaves out those that would take keys needed by macOS and other apps, such as `⌘V`.
- Exported files contain the full paths of your apps and files, so check them before you share them.
- Each Terminal command runs in its own shell with your user's permissions, so variables and aliases do not carry over. Interactive programs such as `sudo`, `vim`, or `python3` are not supported.
- If another app changes a note while you are writing in it, both versions are kept.
- The notes of version 0.7.0, which were lines of a text file, become Markdown files the first time you look at them. The old file stays, as `notes-old.txt`.
- The file search leaves out hidden files, the Library, and folders made by tools, such as `node_modules`.
- ZIP, 7z, TAR, and RAR archives cannot be converted.

## Privacy

- There are no accounts and no analytics. Your shortcuts are one file on your Mac: `~/Library/Application Support/ShortcutLauncherV2/shortcuts.json`.
- Timers and reminders are saved on your Mac until they ring or you remove them.
- Notes are Markdown files, on your Mac or in the folder you choose. The app reads them only when you write about notes.
- What is playing is read only while the capsule shows it. It is not saved or sent anywhere.
- Searches, calculations, the lists of apps and files, and Terminal commands are not saved. The names of your files are read only if you turn them on, and stay in memory while the app is open.
- To look for updates, the app asks GitHub for the latest version. It sends nothing about you or your shortcuts, and you can turn the automatic check off.
- A web search goes to the engine or the website you chose, through your browser, only when you open that result.
- The first conversion asks for permission to read the selection in the Finder.

## Build it yourself

You need Swift 6, from Xcode or its Command Line Tools. There are no third-party dependencies.

```bash
./scripts/build-app.sh
open dist/ShortcutApp.app
```

A copy you build installs the updates published here. To publish your own, make a key with `swift scripts/update-key.swift create`, put its public half and your repository in `UpdateSource.gitHub`, and add to each release the zip and its signature, made with `swift scripts/update-key.swift sign FILE.zip`.

macOS ties settings and permissions to the bundle identifier. To use your own, create `scripts/local.env`, which Git ignores, and keep the same one between builds:

```bash
BUNDLE_ID=com.yourname.shortcutlauncher
```

<details>
<summary><b>Code, checks, and translations</b></summary>

<br>

The app uses SwiftUI and AppKit.

| Folder | Content |
| --- | --- |
| `Sources/ShortcutApp` | Windows, capsules, hotkeys, and settings |
| `Sources/ShortcutCore` | Shortcuts, storage, Terminal commands, and languages |
| `Sources/ShortcutConversion` | File conversion |
| `Resources` | Translations, one folder for each language |
| `Assets` | The icon, and the music of the introduction, which `scripts/make-music.swift` calculates from nothing |
| `Tests` | Checks for single parts of the interface |

Run the main checks:

```bash
swift run ShortcutCoreChecks
swift run ShortcutConversionChecks
swift run LocalizationChecks
```

The texts in the code are in Italian and are also the keys of the `Localizable.strings` files. Every text the user can read goes through the `tr()` function. `LocalizationChecks` fails when a translation is missing or leaves out a value, such as a file name.

</details>

## How it was made

I designed and tested this app. The code was written with AI (Claude), as you can see in the commits. If you find a problem, please open an issue.

## License

Shortcut Launcher is open source under the [MIT License](LICENSE).
