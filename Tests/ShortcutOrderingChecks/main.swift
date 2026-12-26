import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func shortcut(_ name: String, _ action: ShortcutAction, keyCode: UInt16) -> ShortcutDefinition {
    ShortcutDefinition(
        name: name,
        action: action,
        hotKey: ShortcutHotKey(keyCode: keyCode, modifiers: .command)
    )
}

@main
enum ShortcutOrderingChecks {
    static func main() {
        let current = ShortcutListOrder.current
        let cycle = [current.next, current.next.next, current.next.next.next, current.next.next.next.next]
        check(
            cycle == [.nameAscending, .nameDescending, .actionType, .current],
            "order cycle advances A–Z, Z–A, action type, then current"
        )
        check(
            [current, .nameAscending, .nameDescending, .actionType].map(\.title)
                == ["Ordine attuale", "A–Z", "Z–A", "Tipo di azione"],
            "each order exposes its accessible Italian label"
        )

        let saved = [
            shortcut("Beta", .openWebsite(url: "https://beta.example"), keyCode: 1),
            shortcut("alpha", .openApplication(path: "/Applications/Alpha.app"), keyCode: 2),
            shortcut("Same", .openItem(path: "/tmp/first"), keyCode: 3),
            shortcut("same", .openItem(path: "/tmp/second"), keyCode: 4)
        ]
        check(
            ShortcutListOrder.current.applying(to: saved).map(\.id) == saved.map(\.id),
            "current order preserves the saved sequence"
        )
        check(
            ShortcutListOrder.nameAscending.applying(to: saved).map(\.name)
                == ["alpha", "Beta", "Same", "same"],
            "A–Z sorts names case-insensitively and keeps ties stable"
        )
        check(
            ShortcutListOrder.nameDescending.applying(to: saved).map(\.name)
                == ["Same", "same", "Beta", "alpha"],
            "Z–A sorts names in reverse and keeps ties stable"
        )
        let searchable = [
            shortcut("Zulu docs", .openItem(path: "/tmp/zulu-docs"), keyCode: 10),
            shortcut("Alpha docs", .openWebsite(url: "https://alpha-docs.example"), keyCode: 11),
            shortcut("unrelated", .openApplication(path: "/Applications/Other.app"), keyCode: 12)
        ]
        check(
            ShortcutListOrder.nameAscending.applying(to: searchable, matching: "docs").map(\.name)
                == ["Alpha docs", "Zulu docs"],
            "search filters shortcut matches and sorts only the visible results"
        )

        let mixedActions = [
            shortcut("site 1", .openWebsite(url: "https://one.example"), keyCode: 5),
            shortcut("folder", .openItem(path: "/tmp/folder"), keyCode: 6),
            shortcut("app 1", .openApplication(path: "/Applications/One.app"), keyCode: 7),
            shortcut("browser", .openDefaultBrowser, keyCode: 8),
            shortcut("search", .searchWeb, keyCode: 13),
            shortcut("site 2", .openWebsite(url: "https://two.example"), keyCode: 9),
            shortcut("app 2", .openApplication(path: "/Applications/Two.app"), keyCode: 10),
            shortcut("convert", .convertFile, keyCode: 11),
            shortcut("terminal", .runTerminalCommand(command: "printf terminal"), keyCode: 12),
            shortcut("work", .openTogether([.openWebsite(url: "https://one.example")]), keyCode: 14)
        ]
        check(
            ShortcutListOrder.actionType.applying(to: mixedActions).map(\.name)
                == ["app 1", "browser", "app 2", "work", "site 1", "search", "site 2", "folder", "convert", "terminal"],
            "action type keeps terminal commands in their own final group"
        )
        check(
            ShortcutListOrder.nameAscending.applying(to: []).isEmpty,
            "sorting an empty result stays empty"
        )
    }
}
