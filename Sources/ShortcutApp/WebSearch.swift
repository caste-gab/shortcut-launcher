import AppKit
import Combine
import ShortcutCore
import SwiftUI

enum SearchEngine: String, CaseIterable, Identifiable {
    case google
    case duckDuckGo
    case bing
    case ecosia
    case brave
    case qwant

    static let key = "searchEngine"

    static func value(from defaults: UserDefaults) -> SearchEngine {
        defaults.string(forKey: key).flatMap(SearchEngine.init) ?? .google
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        case .bing: "Bing"
        case .ecosia: "Ecosia"
        case .brave: "Brave Search"
        case .qwant: "Qwant"
        }
    }

    private var address: String {
        switch self {
        case .google: "https://www.google.com/search"
        case .duckDuckGo: "https://duckduckgo.com/"
        case .bing: "https://www.bing.com/search"
        case .ecosia: "https://www.ecosia.org/search"
        case .brave: "https://search.brave.com/search"
        case .qwant: "https://www.qwant.com/"
        }
    }

    /// The page with the results, or nil when there is nothing to search for.
    func url(for text: String) -> URL? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, var components = URLComponents(string: address) else { return nil }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        // URLComponents leaves "+" as it is, but servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

/// What the capsule finds besides the apps and the web.
struct SearchOptions: Equatable {
    static let calculationsKey = "searchCalculations"
    static let filesKey = "searchFiles"

    var calculates = false
    var findsFiles = false

    /// The files are off until the user asks for them: macOS wants a permission to show them.
    static func value(from defaults: UserDefaults) -> SearchOptions {
        SearchOptions(
            calculates: defaults.object(forKey: calculationsKey) as? Bool ?? true,
            findsFiles: defaults.bool(forKey: filesKey)
        )
    }
}

enum SearchResult: Identifiable, Equatable {
    case calculation(Calculation)
    case application(InstalledApplication)
    case file(FoundFile)
    case web(text: String, url: URL)

    var id: String {
        switch self {
        case .calculation: "calculation"
        case .application(let application): application.url.path
        case .file(let file): file.id
        case .web: "web"
        }
    }

    /// What the result opens: an app, a file, or a web page. A calculation opens nothing.
    var url: URL? {
        switch self {
        case .calculation: nil
        case .application(let application): application.url
        case .file(let file): file.url
        case .web(_, let url): url
        }
    }
}

@MainActor
final class WebSearchModel: ObservableObject {
    static let rowHeight: CGFloat = 40
    static let listInset: CGFloat = 6
    private static let mostFiles = 4
    private static let mostApplicationsAndFiles = 7
    /// The capsule with a calculation, apps, files, and the web search.
    static let tallestHeight = height(rows: mostApplicationsAndFiles + 2)

    let engine: SearchEngine
    private let options: SearchOptions
    private let findFiles: FileSearch.Find
    private var files: [FoundFile] = []
    private var fileSearch: Task<Void, Never>?
    private var hasMoved = false
    var onSizeChange: (() -> Void)?
    @Published private(set) var results: [SearchResult] = []
    @Published private(set) var selection = 0
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            hasMoved = false
            update(keeping: nil)
            lookForFiles()
        }
    }
    var applications: [InstalledApplication] {
        // Return must keep opening what the user is looking at.
        didSet { update(keeping: selected?.id) }
    }

    init(
        engine: SearchEngine,
        applications: [InstalledApplication],
        options: SearchOptions = SearchOptions(),
        findFiles: @escaping FileSearch.Find = { await FileSearch.find($0) }
    ) {
        self.engine = engine
        self.applications = applications
        self.options = options
        self.findFiles = findFiles
    }

    deinit { fileSearch?.cancel() }

    var selected: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    var size: CGSize { CGSize(width: FloatingSearchField.capsuleWidth, height: Self.height(rows: results.count)) }

    func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        hasMoved = true
        selection = (selection + offset + results.count) % results.count
    }

    /// The files arrive a moment after the rest, so typing never waits for them.
    private func lookForFiles() {
        fileSearch?.cancel()
        guard options.findsFiles else { return }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        fileSearch = Task { [weak self, findFiles] in
            // Typing quickly starts one search, not one for each letter.
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let found = await findFiles(text)
            guard !Task.isCancelled, let self, found != files else { return }
            files = found
            update(keeping: hasMoved ? selected?.id : nil)
        }
    }

    private func update(keeping id: String?) {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let web = engine.url(for: text).map { SearchResult.web(text: text, url: $0) }
        let calculation = options.calculates ? Calculation(text).map(SearchResult.calculation) : nil
        let applications = matchingApplications(applications, query: text)
        let files = matchingFiles(files, query: text)
            .prefix(min(Self.mostFiles, Self.mostApplicationsAndFiles - applications.count))
        results = [calculation].compactMap { $0 } + applications.map(SearchResult.application)
            + files.map(SearchResult.file) + [web].compactMap { $0 }
        selection = results.firstIndex { $0.id == id } ?? 0
        onSizeChange?()
    }

    private static func height(rows: Int) -> CGFloat {
        CapsuleStyle.height + (rows == 0 ? 0 : CGFloat(rows) * rowHeight + listInset)
    }
}

/// Opens a capsule at the pointer that finds the apps and files of this Mac, calculates, and searches
/// the web, then hands over what to open.
@MainActor
final class WebSearchCoordinator {
    private let presenter: FloatingCapsulePresenter
    private let engine: @MainActor () -> SearchEngine
    private let options: @MainActor () -> SearchOptions
    private let copy: @MainActor (String) -> Void
    private let catalog: ApplicationCatalog
    private var catalogUpdates: AnyCancellable?

    init(
        pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation },
        engine: @escaping @MainActor () -> SearchEngine = { SearchEngine.value(from: .standard) },
        options: @escaping @MainActor () -> SearchOptions = { SearchOptions.value(from: .standard) },
        copy: @escaping @MainActor (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        },
        catalog: ApplicationCatalog
    ) {
        presenter = FloatingCapsulePresenter(pointerLocation: pointerLocation)
        self.engine = engine
        self.options = options
        self.copy = copy
        self.catalog = catalog
    }

    func toggle(onOpen: @escaping @MainActor (URL) -> Void) {
        guard !presenter.isOpen else {
            close()
            return
        }
        let model = WebSearchModel(engine: engine(), applications: catalog.applications, options: options())
        catalogUpdates = catalog.$applications.dropFirst().sink { [weak model] in model?.applications = $0 }
        let open: @MainActor (SearchResult) -> Void = { [weak self] result in
            self?.close()
            if case .calculation(let calculation) = result { self?.copy(calculation.copied()) }
            if let url = result.url { onOpen(url) }
        }
        model.onSizeChange = { [weak self, weak model] in
            if let model { self?.presenter.resize(to: model.size) }
        }
        presenter.show(
            size: model.size,
            tallest: WebSearchModel.tallestHeight,
            onKeyDown: { event in
                switch event.keyCode {
                case 125: model.moveSelection(by: 1)
                case 126: model.moveSelection(by: -1)
                case 36, 76: if let result = model.selected { open(result) }
                default: return false
                }
                return true
            },
            content: WebSearchView(model: model, open: open)
        )
    }

    func close() {
        presenter.close()
    }
}

struct WebSearchView: View {
    @ObservedObject var model: WebSearchModel
    let open: (SearchResult) -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CapsuleStyle.height / 2, style: .circular)
    }

    var body: some View {
        VStack(spacing: 0) {
            field
            VStack(spacing: 0) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, result in
                    SearchResultRow(result: result, engine: model.engine, isSelected: index == model.selection) {
                        open(result)
                    }
                }
            }
            .padding(.horizontal, WebSearchModel.listInset)
            Spacer(minLength: 0)
        }
        .frame(width: model.size.width, height: model.size.height)
        .clipShape(shape)
        .modifier(FloatingCapsuleSurface(shape: shape, isFocused: true))
        .padding(TerminalCapsuleMetrics.shadowMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var field: some View {
        FloatingSearchField(
            label: tr("Cerca app o sul web"),
            placeholder: tr("Cerca app o su \(model.engine.title)…"),
            text: $model.query
        )
        // Lines up with the icons of the results.
        .padding(.leading, WebSearchModel.listInset + SearchResultRow.inset)
        .padding(.trailing, 14)
        .frame(height: CapsuleStyle.height)
    }
}

private struct SearchResultRow: View {
    static let inset: CGFloat = 6

    let result: SearchResult
    let engine: SearchEngine
    let isSelected: Bool
    let open: () -> Void
    // The pointer only highlights: the capsule opens under it, so it must not change what Return opens.
    @StateObject private var hover = CapsuleHover()

    private var fillOpacity: Double {
        isSelected ? CapsuleStyle.hoverFillOpacity : hover.isInside ? CapsuleStyle.fillOpacity : 0
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                switch result {
                case .calculation(let calculation):
                    CapsuleChip(systemImage: "equal", isSelected: isSelected)
                    CapsuleLabel(title: calculation.formatted())
                    kind(copyLabel(calculation.angle))
                case .application(let application):
                    icon(NSWorkspace.shared.icon(forFile: application.url.path))
                    CapsuleLabel(title: application.name)
                    kind(tr("App"))
                case .file(let file):
                    icon(file.icon)
                    CapsuleLabel(title: file.name)
                    // The folder tells apart files with the same name.
                    kind(shortened(file.folderName))
                case .web(let text, _):
                    CapsuleChip(systemImage: "globe", isSelected: isSelected)
                    CapsuleLabel(title: text)
                    kind(tr("Cerca su \(engine.title)"))
                }
            }
            .padding(.leading, Self.inset)
            .padding(.trailing, 12)
            .frame(height: WebSearchModel.rowHeight)
            .background(.white.opacity(fillOpacity), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isInside = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func icon(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .frame(width: CapsuleStyle.controlSize, height: CapsuleStyle.controlSize)
            .accessibilityHidden(true)
    }

    private func copyLabel(_ angle: Calculation.Angle?) -> String {
        switch angle {
        case .degrees: tr("Copia · in gradi")
        case .radians: tr("Copia · in radianti")
        case nil: tr("Copia risultato")
        }
    }

    private func kind(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(CapsuleStyle.secondaryText)
            .fixedSize()
    }

    /// A long folder name must leave room for the name of the file.
    private func shortened(_ name: String) -> String {
        name.count > 18 ? name.prefix(17).trimmingCharacters(in: .whitespaces) + "…" : name
    }
}
