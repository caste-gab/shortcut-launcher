import Foundation

/// Something the Mac does when the user asks.
public enum MacCommand: String, CaseIterable, Sendable {
    case lock, sleep, dark, light, emptyTrash
}

/// Something the user can ask about the Mac.
public enum MacStatusKind: CaseIterable, Sendable {
    case battery, disk, address
}

/// What the user writes about the Mac itself: an app to close, a command, or how it is. The words are in English,
/// Italian, and Spanish, whatever the language of the app.
public enum MacRequest: Equatable, Sendable {
    /// The open apps with this name, or all of them when it is empty.
    case quit(String)
    case command(MacCommand)
    case status(MacStatusKind)
    /// All that the Mac can say and do.
    case everything

    private static let quitWords: Set<String> = ["chiudi", "quit", "close", "cierra", "cerrar"]
    /// Small words that change nothing: "blocca lo schermo" is "blocca schermo".
    private static let links: Set<String> = ["il", "lo", "la", "el", "en", "the", "my", "mi", "mio"]
    private static let phrases: [(MacRequest, [String])] = [
        (.command(.lock), ["blocca", "blocca schermo", "blocca mac", "lock", "lock screen", "lock mac", "bloquear", "bloquea", "bloquear pantalla", "bloquear mac"]),
        (.command(.sleep), ["stop", "metti in stop", "sospendi", "sospendi mac", "sleep", "sleep mac", "reposo", "suspender", "suspender mac"]),
        (.command(.dark), ["tema scuro", "modalita scura", "dark mode", "dark theme", "tema oscuro", "modo oscuro"]),
        (.command(.light), ["tema chiaro", "modalita chiara", "light mode", "light theme", "tema claro", "modo claro"]),
        (.command(.emptyTrash), ["svuota cestino", "empty trash", "empty bin", "vaciar papelera", "vacia papelera"]),
        (.status(.battery), ["batteria", "battery", "bateria"]),
        (.status(.disk), ["disco", "spazio disco", "spazio libero", "disk", "disk space", "free space", "storage", "espacio disco", "espacio libre"]),
        (.status(.address), ["ip", "indirizzo ip", "ip address", "direccion ip"]),
        (.everything, ["mac"])
    ]

    /// Nil when the text is not one of these, also when it goes on with other words.
    public init?(_ text: String) {
        guard text.count <= 200 else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first.map(Self.plain) else { return nil }
        if Self.quitWords.contains(first) {
            self = .quit(words.dropFirst().joined(separator: " "))
            return
        }
        let phrase = words.map(Self.plain).filter { !Self.links.contains($0) }.joined(separator: " ")
        guard let (request, _) = Self.phrases.first(where: { $0.1.contains(phrase) }) else { return nil }
        self = request
    }

    private static func plain(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
