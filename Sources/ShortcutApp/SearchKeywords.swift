import Foundation
import ShortcutCore
import SwiftUI

enum SearchKeywordError: LocalizedError {
    case word, duplicate, address, placeholder

    var errorDescription: String? {
        switch self {
        case .word: tr("La parola chiave deve essere una parola sola e non può iniziare con «!».")
        case .duplicate: tr("Questa parola chiave è già usata.")
        case .address: tr("L’indirizzo del sito non è valido.")
        case .placeholder: tr("Nell’indirizzo manca \(SearchKeyword.placeholder), che segna il posto della ricerca.")
        }
    }
}

/// A word that sends what follows it to a site: "yt gatti" searches gatti on YouTube.
struct SearchKeyword: Codable, Equatable, Identifiable {
    /// Marks where the search goes, as in the browsers.
    static let placeholder = "%s"
    static let key = "searchKeywords"

    var word: String
    var name: String
    var address: String

    var id: String { word.lowercased() }

    /// Offered until the user changes the list.
    static var starters: [SearchKeyword] {
        [
            SearchKeyword(word: "yt", name: "YouTube", address: "https://www.youtube.com/results?search_query=%s"),
            SearchKeyword(
                word: "wiki", name: "Wikipedia",
                address: "https://\(currentLanguageCode()).wikipedia.org/w/index.php?search=%s"
            ),
            SearchKeyword(word: "maps", name: "Google Maps", address: "https://www.google.com/maps/search/?api=1&query=%s")
        ]
    }

    static func value(from defaults: UserDefaults) -> [SearchKeyword] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([SearchKeyword].self, from: $0) } ?? starters
    }

    static func save(_ keywords: [SearchKeyword], to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(keywords), forKey: key)
    }

    /// The keyword as it can be saved, or the reason why it cannot.
    static func checked(word: String, name: String, address: String, others: [SearchKeyword]) throws -> SearchKeyword {
        let keyword = SearchKeyword(
            word: word.trimmingCharacters(in: .whitespacesAndNewlines),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            address: address.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard !keyword.word.isEmpty, !keyword.word.contains(where: \.isWhitespace), keyword.word.first != FileSearch.mark else {
            throw SearchKeywordError.word
        }
        guard !others.contains(where: { $0.isCalled(keyword.word) }) else { throw SearchKeywordError.duplicate }
        // The search must not choose the site, only what to look for there.
        guard !keyword.address.contains(where: \.isWhitespace), let host = keyword.url(for: "a")?.host,
              host == keyword.url(for: "b")?.host else { throw SearchKeywordError.address }
        guard keyword.url(for: "a") != keyword.url(for: "b") else { throw SearchKeywordError.placeholder }
        return keyword
    }

    var title: String {
        guard name.isEmpty else { return name }
        let host = url(for: "a")?.host ?? address
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The words to search on the site, when the text starts with the keyword.
    func search(in text: String) -> String? {
        let parts = text.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard parts.count == 2, isCalled(String(parts[0])) else { return nil }
        let search = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty ? nil : search
    }

    /// The page with the results.
    func url(for search: String) -> URL? {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let search = search.addingPercentEncoding(withAllowedCharacters: plain) else { return nil }
        let full = address.contains("://") ? address : "https://" + address
        // Browsers write the mark as %25s when the user searches it on the site to copy the address.
        let filled = full.replacingOccurrences(of: "%25s", with: Self.placeholder)
            .replacingOccurrences(of: Self.placeholder, with: search)
        guard let url = URL(string: filled), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    private func isCalled(_ other: String) -> Bool {
        word.compare(other, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

/// The keywords in the settings, saved at every change.
@MainActor
final class SearchKeywordList: ObservableObject {
    @Published private(set) var keywords: [SearchKeyword]
    @Published var editor: SearchKeywordEditor?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        keywords = SearchKeyword.value(from: defaults)
    }

    func beginEditing(_ keyword: SearchKeyword? = nil) {
        editor = SearchKeywordEditor(existing: keyword)
    }

    func saveEditor() {
        guard let editor else { return }
        do {
            let keyword = try SearchKeyword.checked(
                word: editor.word, name: editor.name, address: editor.address,
                others: keywords.filter { $0.id != editor.existing?.id }
            )
            if let index = keywords.firstIndex(where: { $0.id == editor.existing?.id }) {
                keywords[index] = keyword
            } else {
                keywords.append(keyword)
            }
            SearchKeyword.save(keywords, to: defaults)
            self.editor = nil
        } catch {
            editor.problem = error as? SearchKeywordError
        }
    }

    func delete(_ keyword: SearchKeyword) {
        keywords.removeAll { $0.id == keyword.id }
        SearchKeyword.save(keywords, to: defaults)
    }
}

@MainActor
final class SearchKeywordEditor: ObservableObject, Identifiable {
    let existing: SearchKeyword?
    @Published var word: String
    @Published var name: String
    @Published var address: String
    @Published var problem: SearchKeywordError?

    init(existing: SearchKeyword?) {
        self.existing = existing
        word = existing?.word ?? ""
        name = existing?.name ?? ""
        address = existing?.address ?? ""
    }
}

struct SearchKeywordEditorView: View {
    @ObservedObject var editor: SearchKeywordEditor
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleStyle.spacing) {
            Text(editor.existing == nil ? tr("Nuova parola chiave") : tr("Modifica parola chiave"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)

            CapsuleField(label: tr("Parola chiave"), text: $editor.word)
            CapsuleField(label: tr("Nome del sito"), text: $editor.name)
            CapsuleField(label: tr("Indirizzo web"), text: $editor.address)

            Text(editor.problem?.localizedDescription
                ?? tr("Cerca \(SearchKeyword.placeholder) nel sito, poi copia qui l’indirizzo della pagina dei risultati."))
                .font(.system(size: 11))
                .foregroundStyle(editor.problem == nil ? CapsuleStyle.secondaryText : CapsuleStyle.warning)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)

            HStack(spacing: CapsuleStyle.spacing) {
                Spacer()
                Button(tr("Annulla"), role: .cancel, action: onCancel)
                    .buttonStyle(CapsuleButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(editor.existing == nil ? tr("Crea") : tr("Salva"), action: onSave)
                    .buttonStyle(CapsuleButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(width: 420)
        .tint(.white)
    }
}
