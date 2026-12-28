import Foundation
import Observation

public struct ShortcutModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = ShortcutModifiers(rawValue: 1)
    public static let option = ShortcutModifiers(rawValue: 2)
    public static let control = ShortcutModifiers(rawValue: 4)
    public static let shift = ShortcutModifiers(rawValue: 8)

    public var symbols: [String] {
        var symbols: [String] = []
        if contains(.command) { symbols.append("⌘") }
        if contains(.option) { symbols.append("⌥") }
        if contains(.control) { symbols.append("⌃") }
        if contains(.shift) { symbols.append("⇧") }
        return symbols
    }
}

public struct ShortcutHotKey: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt16
    public let modifiers: ShortcutModifiers
    public let keyLabel: String

    public init(keyCode: UInt16, modifiers: ShortcutModifiers, keyLabel: String = "") {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers)
    }

    public var displayText: String {
        (modifiers.symbols + [keyName]).joined(separator: " ")
    }

    /// The modifiers as they are written in a sentence.
    public var modifierNames: String { modifiers.symbols.joined(separator: " ") }

    /// Special keys are recorded as invisible characters, so their symbol comes from the physical key.
    public var keyName: String {
        if keyCode == 49 { return tr("Spazio") }
        if let symbol = Self.specialKeySymbols[keyCode] { return symbol }
        let isVisible = keyLabel.unicodeScalars.contains {
            !$0.properties.isWhitespace
                && ![.control, .privateUse, .unassigned].contains($0.properties.generalCategory)
        }
        return isVisible ? keyLabel : tr("Tasto \(Int(keyCode))")
    }

    private static let specialKeySymbols: [UInt16: String] = [
        36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
        107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]
}

public enum ShortcutAction: Codable, Equatable, Sendable {
    case openApplication(path: String)
    case openWebsite(url: String)
    case openItem(path: String)
    /// Apps, sites, files, and folders. Nothing else: see `isPartOfAGroup`.
    case openTogether([ShortcutAction])
    case openDefaultBrowser
    case searchWeb
    case convertFile
    case controlMusic
    case runTerminalCommand(command: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case value
    }

    private enum ActionType: String, Codable {
        case openApplication
        case openWebsite
        case openItem
        case openTogether
        case openDefaultBrowser
        case searchWeb
        case convertFile
        case controlMusic
        case runTerminalCommand
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(ActionType.self, forKey: .type) {
        case .openApplication:
            self = .openApplication(path: try container.decode(String.self, forKey: .value))
        case .openWebsite:
            self = .openWebsite(url: try container.decode(String.self, forKey: .value))
        case .openItem:
            self = .openItem(path: try container.decode(String.self, forKey: .value))
        case .openTogether:
            self = .openTogether(try container.decode([ShortcutAction].self, forKey: .value))
        case .openDefaultBrowser:
            self = .openDefaultBrowser
        case .searchWeb:
            self = .searchWeb
        case .convertFile:
            self = .convertFile
        case .controlMusic:
            self = .controlMusic
        case .runTerminalCommand:
            self = .runTerminalCommand(command: try container.decode(String.self, forKey: .value))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .openApplication(let path):
            try container.encode(ActionType.openApplication, forKey: .type)
            try container.encode(path, forKey: .value)
        case .openWebsite(let url):
            try container.encode(ActionType.openWebsite, forKey: .type)
            try container.encode(url, forKey: .value)
        case .openItem(let path):
            try container.encode(ActionType.openItem, forKey: .type)
            try container.encode(path, forKey: .value)
        case .openTogether(let actions):
            try container.encode(ActionType.openTogether, forKey: .type)
            try container.encode(actions, forKey: .value)
        case .openDefaultBrowser:
            try container.encode(ActionType.openDefaultBrowser, forKey: .type)
        case .searchWeb:
            try container.encode(ActionType.searchWeb, forKey: .type)
        case .convertFile:
            try container.encode(ActionType.convertFile, forKey: .type)
        case .controlMusic:
            try container.encode(ActionType.controlMusic, forKey: .type)
        case .runTerminalCommand(let command):
            try container.encode(ActionType.runTerminalCommand, forKey: .type)
            try container.encode(command, forKey: .value)
        }
    }

    fileprivate func urlToOpen() throws -> URL {
        switch self {
        case .openApplication(let path):
            let url = URL(fileURLWithPath: path)
            guard path.hasPrefix("/"),
                  Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL" else {
                throw ShortcutError.invalidAction
            }
            return url
        case .openWebsite(let value):
            let parsed = URLComponents(string: value)
            let components = parsed?.scheme == nil
                ? URLComponents(string: "https://\(value)")
                : parsed
            guard let components,
                  let scheme = components.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  let host = components.host,
                  !host.isEmpty,
                  let url = components.url else {
                throw ShortcutError.invalidAction
            }
            return url
        case .openItem(let path):
            guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
                throw ShortcutError.invalidAction
            }
            return URL(fileURLWithPath: path)
        case .openTogether, .openDefaultBrowser, .searchWeb, .convertFile, .controlMusic, .runTerminalCommand:
            throw ShortcutError.invalidAction
        }
    }

    /// What the action opens, in a few words: the name of the app or file, or the address of the site.
    public var targetName: String? {
        switch self {
        case .openApplication(let path):
            return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        case .openWebsite(let address):
            guard let host = try? urlToOpen().host else { return address }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        case .openItem(let path):
            return URL(fileURLWithPath: path).lastPathComponent
        case .openTogether, .openDefaultBrowser, .searchWeb, .convertFile, .controlMusic, .runTerminalCommand:
            return nil
        }
    }

    /// A group may come from a file made by someone else: it must never run a command.
    fileprivate var isPartOfAGroup: Bool {
        switch self {
        case .openApplication, .openWebsite, .openItem: true
        case .openTogether, .openDefaultBrowser, .searchWeb, .convertFile, .controlMusic, .runTerminalCommand: false
        }
    }

    fileprivate func contains(_ query: String) -> Bool {
        switch self {
        case .openApplication(let text), .openWebsite(let text), .openItem(let text), .runTerminalCommand(let text):
            text.localizedCaseInsensitiveContains(query)
        case .openTogether(let actions):
            actions.contains { $0.contains(query) }
        case .openDefaultBrowser, .searchWeb, .convertFile, .controlMusic:
            false
        }
    }
}

public struct ShortcutDefinition: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var action: ShortcutAction
    public var hotKey: ShortcutHotKey

    public init(
        id: UUID = UUID(),
        name: String,
        action: ShortcutAction,
        hotKey: ShortcutHotKey
    ) {
        self.id = id
        self.name = name
        self.action = action
        self.hotKey = hotKey
    }

    public func matches(searchTerm: String) -> Bool {
        let query = searchTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return name.localizedCaseInsensitiveContains(query) || action.contains(query)
    }
}

public enum ShortcutError: LocalizedError, Equatable {
    case emptyName
    case invalidAction
    case invalidHotKey
    case duplicateHotKey
    case duplicateShortcutID
    case shortcutNotFound
    case couldNotOpen
    /// Things of a group that are not on this Mac any more.
    case missing([String])
    /// Things of a group that did not open, while the others did.
    case notOpened([String])

    public var errorDescription: String? {
        switch self {
        case .emptyName: tr("Inserisci un nome per la shortcut.")
        case .invalidAction: tr("L'azione o il contenuto inserito non è valido.")
        case .invalidHotKey: tr("La hotkey deve includere un tasto modificatore.")
        case .duplicateHotKey: tr("Questa hotkey è già assegnata.")
        case .duplicateShortcutID: tr("Il file contiene shortcut duplicate o già presenti.")
        case .shortcutNotFound: tr("La shortcut non esiste più.")
        case .couldNotOpen: tr("macOS non è riuscito ad aprire l'elemento.")
        case .missing(let names): tr("Non trovo \(names.joined(separator: ", ")). Togli o scegli di nuovo quello che manca.")
        case .notOpened(let names): tr("Non riesco ad aprire: \(names.joined(separator: ", ")).")
        }
    }
}

@Observable
public final class ShortcutStore {
    public private(set) var shortcuts: [ShortcutDefinition]
    private let fileURL: URL

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            shortcuts = try JSONDecoder().decode([ShortcutDefinition].self, from: data)
        } else {
            shortcuts = []
        }
    }

    @discardableResult
    public func create(
        name: String,
        action: ShortcutAction,
        hotKey: ShortcutHotKey
    ) throws -> ShortcutDefinition {
        let shortcut = ShortcutDefinition(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            action: action,
            hotKey: hotKey
        )
        try validate(shortcut)
        try validateUniqueHotKey(hotKey)
        try save(shortcuts + [shortcut])
        return shortcut
    }

    public func update(_ shortcut: ShortcutDefinition) throws {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else {
            throw ShortcutError.shortcutNotFound
        }
        var edited = shortcut
        edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        try validate(edited)
        try validateUniqueHotKey(edited.hotKey, excluding: edited.id)

        var updated = shortcuts
        updated[index] = edited
        try save(updated)
    }

    public func delete(id: UUID) throws {
        guard let index = shortcuts.firstIndex(where: { $0.id == id }) else {
            throw ShortcutError.shortcutNotFound
        }
        var updated = shortcuts
        updated.remove(at: index)
        try save(updated)
    }

    /// Puts back a deleted shortcut in its place. What it opens may be gone meanwhile: it comes back as it was.
    public func restore(_ shortcut: ShortcutDefinition, at index: Int) throws {
        guard !shortcuts.contains(where: { $0.id == shortcut.id }) else { throw ShortcutError.duplicateShortcutID }
        try validate(shortcut, allowingStaleLocalPaths: true)
        try validateUniqueHotKey(shortcut.hotKey)
        var updated = shortcuts
        updated.insert(shortcut, at: min(max(index, 0), updated.count))
        try save(updated)
    }

    /// Puts the shortcuts in this order. Those it does not name stay at the end, as they were.
    public func reorder(_ ids: [UUID]) throws {
        let places = Dictionary(zip(ids, ids.indices), uniquingKeysWith: { first, _ in first })
        try save(shortcuts.enumerated()
            .sorted { (places[$0.element.id] ?? ids.count, $0.offset) < (places[$1.element.id] ?? ids.count, $1.offset) }
            .map(\.element))
    }

    public func exportData() throws -> Data {
        try JSONEncoder().encode(shortcuts)
    }

    public func importShortcuts(from data: Data) throws {
        try importShortcuts(JSONDecoder().decode([ShortcutDefinition].self, from: data))
    }

    public func importShortcuts(_ imported: [ShortcutDefinition]) throws {
        var ids = Set(shortcuts.map(\.id))
        var hotKeys = Set(shortcuts.map(\.hotKey))
        for shortcut in imported {
            guard ids.insert(shortcut.id).inserted else {
                throw ShortcutError.duplicateShortcutID
            }
            guard hotKeys.insert(shortcut.hotKey).inserted else {
                throw ShortcutError.duplicateHotKey
            }
            try validate(shortcut, allowingStaleLocalPaths: true)
        }
        try save(shortcuts + imported)
    }

    private func validate(
        _ shortcut: ShortcutDefinition,
        allowingStaleLocalPaths: Bool = false
    ) throws {
        guard !shortcut.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShortcutError.emptyName
        }
        guard !shortcut.hotKey.modifiers.isEmpty,
              shortcut.hotKey.modifiers.rawValue & 0xF0 == 0 else {
            throw ShortcutError.invalidHotKey
        }
        switch shortcut.action {
        case .openDefaultBrowser, .searchWeb, .convertFile, .controlMusic, .runTerminalCommand:
            return
        case .openApplication(let path) where allowingStaleLocalPaths,
             .openItem(let path) where allowingStaleLocalPaths:
            guard path.hasPrefix("/") else { throw ShortcutError.invalidAction }
        case .openTogether(let actions):
            guard !actions.isEmpty, actions.allSatisfy(\.isPartOfAGroup) else { throw ShortcutError.invalidAction }
            let missing = actions.filter { (try? $0.urlToOpen()) == nil }
            guard missing.isEmpty || allowingStaleLocalPaths else {
                throw ShortcutError.missing(missing.compactMap(\.targetName))
            }
        default:
            _ = try shortcut.action.urlToOpen()
        }
    }

    private func validateUniqueHotKey(_ hotKey: ShortcutHotKey, excluding id: UUID? = nil) throws {
        guard !shortcuts.contains(where: {
            $0.id != id && $0.hotKey == hotKey
        }) else {
            throw ShortcutError.duplicateHotKey
        }
    }

    private func save(_ updated: [ShortcutDefinition]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(updated)
        try data.write(to: fileURL, options: .atomic)
        shortcuts = updated
    }
}

public struct ShortcutRunner {
    private let openURL: (URL) -> Bool
    private let openDefaultBrowser: () -> Bool

    public init(
        openURL: @escaping (URL) -> Bool,
        openDefaultBrowser: @escaping () -> Bool = { false }
    ) {
        self.openURL = openURL
        self.openDefaultBrowser = openDefaultBrowser
    }

    public func run(_ action: ShortcutAction) throws {
        if case .openDefaultBrowser = action {
            guard openDefaultBrowser() else {
                throw ShortcutError.couldNotOpen
            }
            return
        }
        if case .openTogether(let actions) = action {
            let failed = actions.filter { action in
                guard action.isPartOfAGroup, let url = try? action.urlToOpen() else { return true }
                return !openURL(url)
            }
            guard failed.isEmpty else { throw ShortcutError.notOpened(failed.compactMap(\.targetName)) }
            return
        }
        guard openURL(try action.urlToOpen()) else {
            throw ShortcutError.couldNotOpen
        }
    }
}
