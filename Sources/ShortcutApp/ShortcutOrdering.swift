import ShortcutCore

enum ShortcutListOrder {
    case current
    case nameAscending
    case nameDescending
    case actionType

    var next: ShortcutListOrder {
        switch self {
        case .current: .nameAscending
        case .nameAscending: .nameDescending
        case .nameDescending: .actionType
        case .actionType: .current
        }
    }

    var title: String {
        switch self {
        case .current: tr("Ordine attuale")
        case .nameAscending: "A–Z"
        case .nameDescending: "Z–A"
        case .actionType: tr("Tipo di azione")
        }
    }

    func applying(to shortcuts: [ShortcutDefinition]) -> [ShortcutDefinition] {
        switch self {
        case .current:
            shortcuts
        case .nameAscending, .nameDescending:
            shortcuts.enumerated()
                .sorted { lhs, rhs in
                    let comparison = lhs.element.name.localizedCaseInsensitiveCompare(rhs.element.name)
                    if comparison == .orderedSame { return lhs.offset < rhs.offset }
                    return self == .nameAscending
                        ? comparison == .orderedAscending
                        : comparison == .orderedDescending
                }
                .map(\.element)
        case .actionType:
            shortcuts.enumerated()
                .sorted { lhs, rhs in
                    let lhsType = actionTypeOrder(lhs.element.action)
                    let rhsType = actionTypeOrder(rhs.element.action)
                    return lhsType == rhsType
                        ? lhs.offset < rhs.offset
                        : lhsType < rhsType
                }
                .map(\.element)
        }
    }

    func applying(to shortcuts: [ShortcutDefinition], matching searchTerm: String) -> [ShortcutDefinition] {
        applying(to: shortcuts.filter { $0.matches(searchTerm: searchTerm) })
    }

    private func actionTypeOrder(_ action: ShortcutAction) -> Int {
        switch action {
        case .openApplication, .openTogether, .openDefaultBrowser: 0
        case .openWebsite, .searchWeb: 1
        case .openItem, .convertFile, .controlMusic: 2
        case .runTerminalCommand: 3
        }
    }
}
