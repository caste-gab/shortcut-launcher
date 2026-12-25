import AppKit
import ShortcutCore
import SwiftUI

enum QuickSearchPreference {
    static let key = "quickSearchHotKey"
    static let defaultHotKey = ShortcutHotKey(keyCode: 49, modifiers: [.command, .shift], keyLabel: " ")

    static func value(from defaults: UserDefaults) -> ShortcutHotKey {
        defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ShortcutHotKey.self, from: $0) } ?? defaultHotKey
    }

    static func save(_ hotKey: ShortcutHotKey, to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(hotKey), forKey: key)
    }
}

/// The shortcuts that match, best first: names that start with the search, then names with a word
/// that starts with it, then names that contain it, then matches in the address or path.
func quickSearchResults(_ shortcuts: [ShortcutDefinition], matching query: String) -> [ShortcutDefinition] {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return shortcuts }

    func rank(_ shortcut: ShortcutDefinition) -> Int? {
        searchRank(of: shortcut.name, for: term) ?? (shortcut.matches(searchTerm: term) ? 3 : nil)
    }

    return shortcuts.enumerated()
        .compactMap { offset, shortcut in rank(shortcut).map { (rank: $0, offset: offset, shortcut: shortcut) } }
        .sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }
        .map(\.shortcut)
}

@MainActor
final class QuickSearchModel: ObservableObject {
    static let width = FloatingSearchField.capsuleWidth
    static let rowHeight: CGFloat = 40
    static let listInset: CGFloat = 6
    static let shadowMargin = TerminalCapsuleMetrics.shadowMargin
    private static let visibleRows = 6

    let shortcuts: [ShortcutDefinition]
    var onSizeChange: (() -> Void)?
    @Published private(set) var results: [ShortcutDefinition]
    @Published private(set) var selection = 0
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            results = quickSearchResults(shortcuts, matching: query)
            selection = 0
            onSizeChange?()
        }
    }

    init(shortcuts: [ShortcutDefinition]) {
        self.shortcuts = shortcuts
        results = shortcuts
    }

    var selected: ShortcutDefinition? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    var message: String? {
        if shortcuts.isEmpty { return tr("Non hai ancora creato shortcut") }
        return results.isEmpty ? tr("Nessuna shortcut trovata") : nil
    }

    var size: CGSize { CGSize(width: Self.width, height: height(rows: results.count)) }
    var tallestHeight: CGFloat { height(rows: shortcuts.count) }

    func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + offset + results.count) % results.count
    }

    private func height(rows: Int) -> CGFloat {
        CapsuleStyle.height + CGFloat(min(max(rows, 1), Self.visibleRows)) * Self.rowHeight + Self.listInset
    }
}

/// Opens a capsule at the pointer to find and run a shortcut from the keyboard.
@MainActor
final class QuickSearchCoordinator {
    private let presenter: FloatingCapsulePresenter

    init(pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }) {
        presenter = FloatingCapsulePresenter(pointerLocation: pointerLocation)
    }

    func toggle(shortcuts: [ShortcutDefinition], onRun: @escaping @MainActor (UUID) -> Void) {
        guard !presenter.isOpen else {
            close()
            return
        }
        let model = QuickSearchModel(shortcuts: shortcuts)
        let run: @MainActor (UUID) -> Void = { [weak self] id in
            // The shortcut may open another capsule, which needs the keyboard.
            self?.close()
            onRun(id)
        }
        model.onSizeChange = { [weak self, weak model] in
            if let model { self?.presenter.resize(to: model.size) }
        }
        presenter.show(
            size: model.size,
            tallest: model.tallestHeight,
            onKeyDown: { Self.handle($0, model: model, run: run) },
            content: QuickSearchView(model: model, run: run)
        )
    }

    func close() {
        presenter.close()
    }

    private static func handle(
        _ event: NSEvent,
        model: QuickSearchModel,
        run: (UUID) -> Void
    ) -> Bool {
        switch event.keyCode {
        case 125: model.moveSelection(by: 1)
        case 126: model.moveSelection(by: -1)
        case 36, 76: if let shortcut = model.selected { run(shortcut.id) }
        default: return false
        }
        return true
    }
}

struct QuickSearchView: View {
    @ObservedObject var model: QuickSearchModel
    let run: (UUID) -> Void

    // Same corners as the Terminal capsule when it grows.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CapsuleStyle.height / 2, style: .circular)
    }

    var body: some View {
        VStack(spacing: 0) {
            field
            if let message = model.message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(CapsuleStyle.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: QuickSearchModel.rowHeight)
            } else {
                list
            }
            Spacer(minLength: 0)
        }
        .frame(width: model.size.width, height: model.size.height)
        .clipShape(shape)
        .modifier(FloatingCapsuleSurface(shape: shape, isFocused: true))
        .padding(QuickSearchModel.shadowMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var field: some View {
        FloatingSearchField(label: tr("Cerca shortcut"), placeholder: tr("Cerca shortcut…"), text: $model.query)
        // Lines up with the icons of the results.
        .padding(.leading, QuickSearchModel.listInset + QuickSearchRow.inset)
        .padding(.trailing, 14)
        .frame(height: CapsuleStyle.height)
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, shortcut in
                        QuickSearchRow(shortcut: shortcut, isSelected: index == model.selection) {
                            run(shortcut.id)
                        }
                        .id(shortcut.id)
                    }
                }
                .padding(.horizontal, QuickSearchModel.listInset)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .onChange(of: model.selection) { _, _ in
                if let id = model.selected?.id { scroll.scrollTo(id) }
            }
        }
        .padding(.bottom, QuickSearchModel.listInset)
    }
}

private struct QuickSearchRow: View {
    static let inset: CGFloat = 6

    let shortcut: ShortcutDefinition
    let isSelected: Bool
    let run: () -> Void
    // The pointer only highlights: the capsule opens under it, so it must not change what Return runs.
    @StateObject private var hover = CapsuleHover()

    private var fillOpacity: Double {
        isSelected ? CapsuleStyle.hoverFillOpacity : hover.isInside ? CapsuleStyle.fillOpacity : 0
    }

    var body: some View {
        Button(action: run) {
            HStack(spacing: 10) {
                CapsuleChip(
                    systemImage: ShortcutActionChoice(shortcut.action).systemImage,
                    isSelected: isSelected
                )
                CapsuleLabel(title: shortcut.name)
                CapsuleKeys(text: shortcut.hotKey.displayText)
                    .accessibilityLabel(tr("Hotkey \(shortcut.hotKey.displayText)"))
            }
            .padding(.horizontal, Self.inset)
            .frame(height: QuickSearchModel.rowHeight)
            .background(.white.opacity(fillOpacity), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isInside = $0 }
        .accessibilityHint(tr("Esegue questa shortcut"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
