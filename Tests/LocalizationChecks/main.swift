import Foundation
import ShortcutCore

// Run from the main folder of the project: it reads the source code and the translations.

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        print("FAIL: \(message)")
        exit(1)
    }
    print("PASS: \(message)")
}

func checkEmpty(_ problems: [String], _ message: String) {
    check(problems.isEmpty, ([message] + problems).joined(separator: "\n  "))
}

struct Literal {
    let place: String
    /// The text with every interpolation replaced by U+FFFC.
    let text: String
    let isTranslated: Bool
}

/// The text literals of a Swift file, outside comments and including those inside interpolations.
func literals(in source: String, file: String) -> [Literal] {
    let characters = Array(source)
    var found: [Literal] = []
    var line = 1

    func matches(_ text: String, at index: Int) -> Bool {
        let expected = Array(text)
        return index >= 0 && index + expected.count <= characters.count
            && Array(characters[index..<index + expected.count]) == expected
    }

    /// Reads code until the closing parenthesis of an interpolation, or the end of the file.
    func readCode(from start: Int, isInterpolation: Bool) -> Int {
        var index = start
        var depth = 1
        while index < characters.count {
            let character = characters[index]
            if character == "\n" { line += 1 }
            if matches("//", at: index) {
                while index < characters.count, characters[index] != "\n" { index += 1 }
                continue
            }
            if character == "\"" {
                index = readLiteral(from: index)
                continue
            }
            if isInterpolation {
                if character == "(" { depth += 1 }
                if character == ")" { depth -= 1 }
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return index
    }

    func readLiteral(from start: Int) -> Int {
        let isTranslated = matches("tr(", at: start - 3) || matches("everyTranslation(of: ", at: start - 21)
        let place = "\(file):\(line)"
        var text = ""
        var index = start + 1
        while characters[index] != "\"" {
            if matches("\\(", at: index) {
                text.append("\u{FFFC}")
                index = readCode(from: index + 2, isInterpolation: true)
            } else if characters[index] == "\\" {
                text.append(characters[index + 1] == "n" ? "\n" : characters[index + 1])
                index += 2
            } else {
                text.append(characters[index])
                index += 1
            }
        }
        // The raw strings are patterns, not texts.
        if !matches("#", at: start - 1) { found.append(Literal(place: place, text: text, isTranslated: isTranslated)) }
        return index + 1
    }

    _ = readCode(from: 0, isInterpolation: false)
    return found
}

/// Names and technical texts that are the same in every language.
let untranslated: Set<String> = [
    // What macOS shows to who asks it why the Mac does not sleep.
    "Shortcut Launcher keeps the Mac awake",
    // How the app asks macOS about the music.
    "MediaRemote", "MRMediaRemoteSendCommand", "MRMediaRemoteSetElapsedTime", "JavaScript",
    // The same for the screen and the theme, and two names that do not change with the language.
    "AppleInterfaceStyle", "Dark", "SACLockScreenImmediate", "SLSSetAppearanceThemeLegacy", "SkyLight", "CGSSessionScreenIsLocked",
    "Mac", "VPN",
    // Written on the keys of every American MacBook, in any language.
    "Touch ID", "caps lock",
    // Folders of macOS.
    "Caches", "HTTPStorages", "WebKit",
    // The public key of the updates.
    "YdPLku3RToArN/7xZcoyI5zFhJpFO2kq9XKxsuEw6Gw=",
    // The updates: names in the property list of an app, the request to GitHub, and the command that reopens the app.
    "CFBundleShortVersionString", "LSMinimumSystemVersion", "ShortcutLauncher", "User-Agent",
    "while /bin/kill -0 ", " 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open ",
    "Library", "Library/Mobile Documents/com~apple~CloudDocs", "iCloud Drive", "Pods", "DerivedData", "Shortcut Launcher", "ShortcutLauncherV2", "Notes", "notes-old \u{FFFC}.txt", "OK", "Esc", "English", "Italiano", "Español",
    // The sound of a timer, the first keywords of the search, the size of an image, and what stands for the arrow in "10 km → mi".
    "Glass", "Library/Sounds", "YouTube", "Wikipedia", "Google Maps", "\u{FFFC} px", " in ",
    "Google", "DuckDuckGo", "Bing", "Ecosia", "Brave Search", "Qwant",
    "Cerca online", "Cerca app e web", "Search apps and web", "Buscar apps y web", "AppleLanguages", "APPL", "Contents/Resources", "InfoPlist.loctable",
    "CFBundleDisplayName", "CFBundleName", "CFBundlePackageType",
    "A conversion menu needs at least one source file."
]

func canBeRead(_ text: String) -> Bool {
    let words = text.replacingOccurrences(of: "\u{FFFC}", with: "")
    guard words.range(of: "\\p{L}{2}", options: .regularExpression) != nil else { return false }
    let isTechnical = text.range(of: "^(https?:|/|com\\.|public\\.|kMD|-)", options: .regularExpression) != nil
    let looksWritten = text.range(of: "^\\n?\\p{Lu}|[ …’«]", options: .regularExpression) != nil
    return looksWritten && !isTechnical && !text.contains("kMDItem")
}

/// "%lld di %@" and "\(a) di \(b)" become the same text, whatever the type of the values.
func shape(_ key: String) -> String {
    key.replacingOccurrences(of: "%(lld|@)", with: "\u{FFFC}", options: .regularExpression)
}

func placeholders(_ text: String) -> [String] {
    var rest = text[...]
    var found: [String] = []
    while let range = rest.range(of: "%([0-9]\\$)?(lld|@)", options: .regularExpression) {
        found.append(String(rest[range]))
        rest = rest[range.upperBound...]
    }
    return found
}

func checkTranslations(root: URL) throws {
    let sources = root.appendingPathComponent("Sources")
    let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        .compactMap { $0 as? URL }
        // The commands sent to the shell and to the Finder, the names of the units, and the words
        // that the user writes in the three languages,
        // are not read by the user.
        .filter { $0.pathExtension == "swift" && !$0.path.contains("Checks/")
            && !["TerminalCommandRunner.swift", "FinderSelectedFile.swift", "NowPlayingScript.swift", "UnitNames.swift", "ReminderRequest.swift", "MacRequest.swift", "FinderTrash.swift"].contains($0.lastPathComponent) }
    check(files.count > 20, "the source code is found")
    let texts = try files.flatMap {
        literals(in: try String(contentsOf: $0, encoding: .utf8), file: $0.lastPathComponent)
    }
    checkEmpty(
        texts.filter { !$0.isTranslated && canBeRead($0.text) && !untranslated.contains($0.text) }
            .map { "\($0.place) \($0.text)" },
        "every text the user can read is translated"
    )

    var tables: [String: [String: String]] = [:]
    for language in AppLanguage.supported {
        let folder = root.appendingPathComponent("Resources/\(language).lproj")
        tables[language] = NSDictionary(contentsOf: folder.appendingPathComponent("Localizable.strings"))
            as? [String: String] ?? [:]
        let info = NSDictionary(contentsOf: folder.appendingPathComponent("InfoPlist.strings")) as? [String: String]
        let permissions = ["AppleEvents", "DocumentsFolder", "DesktopFolder", "DownloadsFolder"]
        check(
            permissions.allSatisfy { info?["NS\($0)UsageDescription"]?.isEmpty == false },
            "\(language): the permission requests are translated"
        )
    }
    let used = Set(texts.filter(\.isTranslated).map(\.text))
    for (language, table) in tables.sorted(by: { $0.key < $1.key }) {
        let known = Set(table.keys.map(shape))
        checkEmpty(used.subtracting(known).sorted(), "\(language): no translation is missing")
        checkEmpty(known.subtracting(used).sorted(), "\(language): no translation is left over")
        checkEmpty(
            table.filter { placeholders($0.key) != placeholders($0.value) || $0.value.isEmpty }.map(\.key).sorted(),
            "\(language): every value of a text appears in its translation"
        )
    }
    let sameInItalian: Set<String> = ["App", "File", "Hotkey", "Hotkey %@", "Pausa", "Timer"]
    for language in ["en", "es"] {
        checkEmpty(
            tables[language]!.filter { $0.key == $0.value && !sameInItalian.contains($0.key) }.map(\.key).sorted(),
            "\(language): no text is still in Italian"
        )
    }

    let resources = Bundle(url: root.appendingPathComponent("Resources"))!
    let (done, all, name) = (2, 3, "Nota.txt")
    check(
        translate("Convertiti \(done) di \(all) file.", to: "en", in: resources) == "Converted 2 of 3 files."
            && translate("Salvato come \(name)", to: "es", in: resources) == "Guardado como Nota.txt"
            && translate("Annulla (modifica)", to: "it", in: resources) == "Annulla",
        "numbers and names fit in the translated texts"
    )
}

func checkLanguage() {
    func code(_ preferences: String...) -> String { AppLanguage.automatic.code(preferences: preferences) }
    check(
        code("it-IT") == "it" && code("es-MX", "en") == "es" && code("en-IT", "it-IT") == "en",
        "the app follows the first language of macOS"
    )
    check(code("fr-FR", "es-ES") == "es" && code("ja-JP") == "en", "without it, the next one or English is used")
    check(AppLanguage.italian.code(preferences: ["en-US"]) == "it", "a chosen language wins over macOS")

    let suite = "LocalizationChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(AppLanguage.value(from: defaults) == .automatic, "at first the language is automatic")
    AppLanguage.spanish.save(to: defaults)
    check(
        AppLanguage.value(from: defaults) == .spanish
            && defaults.stringArray(forKey: "AppleLanguages")?.first == "es",
        "the choice is remembered, also for the panels of macOS"
    )
    AppLanguage.automatic.save(to: defaults)
    check(
        AppLanguage.value(from: defaults) == .automatic
            && defaults.persistentDomain(forName: suite)?["AppleLanguages"] == nil,
        "going back to automatic leaves nothing behind"
    )
}

try checkTranslations(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
checkLanguage()
