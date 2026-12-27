import AppKit
import ShortcutCore
import SwiftUI

nonisolated(unsafe) var failures = 0
func check(_ condition: Bool, _ message: String) {
    print("\(condition ? "PASS" : "FAIL"): \(message)")
    if !condition { failures += 1 }
}

@MainActor
func settle(_ seconds: TimeInterval = 0.2) {
    RunLoop.main.run(until: Date() + seconds)
}

/// The app with its own folder, and hotkeys that nobody presses.
@MainActor
func makeModel(_ names: [String], in folder: URL) throws -> ShortcutAppModel {
    try? FileManager.default.removeItem(at: folder)
    let store = try ShortcutStore(fileURL: folder.appendingPathComponent("shortcuts.json"))
    for (index, name) in names.enumerated() {
        // Opens an empty capsule, so a click can be seen and does no harm.
        try store.create(name: name, action: .runTerminalCommand(command: ""), hotKey: hotKey(index))
    }
    return ShortcutAppModel(support: folder)
}

func hotKey(_ index: Int) -> ShortcutHotKey {
    ShortcutHotKey(keyCode: [105, 107, 113, 106, 64, 79, 80, 90, 122, 120, 99, 118, 96, 97, 98][index], modifiers: [.command, .option, .control, .shift])
}

@MainActor
func checkUndo(in folder: URL) throws {
    let model = try makeModel(["Alfa", "Bravo", "Charlie", "Delta"], in: folder)
    func names() -> [String] { model.shortcuts.map(\.name) }
    func saved() -> [String] { (try? ShortcutStore(fileURL: folder.appendingPathComponent("shortcuts.json")))?.shortcuts.map(\.name) ?? [] }
    /// What happens in one turn of the app is one step for undo.
    func step(_ action: () -> Void) { action(); settle(0.02) }

    let bravo = model.shortcuts[1]
    step { model.delete(bravo) }
    check(names() == ["Alfa", "Charlie", "Delta"] && model.deletedShortcut == bravo, "A deleted shortcut leaves the list, and the window offers it back")
    model.undoManager.undo()
    check(names() == ["Alfa", "Bravo", "Charlie", "Delta"] && saved() == names() && model.deletedShortcut == nil, "Undo puts it back in its place, also on the disk")
    model.undoManager.redo()
    check(names() == ["Alfa", "Charlie", "Delta"] && saved() == names(), "Redo deletes it again")
    model.undoDelete()
    check(names() == ["Alfa", "Bravo", "Charlie", "Delta"] && model.deletedShortcut == nil, "So does the button, in the other direction")

    step { model.delete(model.shortcuts[3]) }
    step { model.delete(model.shortcuts[0]) }
    check(names() == ["Bravo", "Charlie"], "More than one can be deleted")
    model.undoDelete()
    check(names() == ["Alfa", "Bravo", "Charlie"], "The button puts back the last one")
    model.undoManager.undo(); settle()
    check(names() == ["Alfa", "Bravo", "Charlie", "Delta"], "And after it undo goes on to the one before")

    let charlie = model.shortcuts[2]
    step { model.delete(charlie) }
    try model.save(name: "Echo", action: .runTerminalCommand(command: ""), hotKey: charlie.hotKey)
    model.undoManager.undo()
    check(
        names() == ["Alfa", "Bravo", "Delta", "Echo"] && model.errorMessage?.contains("«Charlie»") == true && model.errorMessage?.contains("«Echo»") == true,
        "When its keys are taken it says by what (\(model.errorMessage ?? "-"))"
    )
    model.dismissError(); settle()
    step { model.delete(model.shortcuts[3]) }
    model.undoManager.undo(); model.undoManager.redo(); model.undoManager.undo()
    step { model.delete(model.shortcuts[3]) }
    check(names() == ["Alfa", "Bravo", "Delta"], "The other one goes away")

    model.undoManager.removeAllActions()
    step { model.move(model.shortcuts[2].id, to: 0) }
    check(names() == ["Delta", "Alfa", "Bravo"] && saved() == names(), "A shortcut can be moved, and the order is saved")
    model.undoManager.undo()
    check(names() == ["Alfa", "Bravo", "Delta"] && saved() == names(), "Undo brings back the order of before")
    model.undoManager.redo()
    check(names() == ["Delta", "Alfa", "Bravo"], "And redo the new one")
    model.move(model.shortcuts[0].id, to: 0); model.move(UUID(), to: 1); model.move(model.shortcuts[0].id, to: 9)
    check(names() == ["Delta", "Alfa", "Bravo"], "A place that does not exist changes nothing")

    model.cycleShortcutListOrder()
    check(model.filteredShortcuts.map(\.name) == ["Alfa", "Bravo", "Delta"] && names().first == "Delta", "Sorting by name does not change the order of the user")
    step { model.move(model.filteredShortcuts[2].id, to: 1) }
    check(names() == ["Alfa", "Delta", "Bravo"] && model.shortcutListOrder == .current, "Moving one in a sorted list starts from what is on the screen")
    check(model.canReorder, "The list can be ordered")
    model.searchText = "a"
    check(!model.canReorder, "But not while only a part of it is shown")
    model.move(model.shortcuts[0].id, to: 2)
    check(names() == ["Alfa", "Delta", "Bravo"], "So nothing moves")
}

@MainActor
func checkDrag() {
    let step = ShortcutDrag.step
    var drag = ShortcutDrag(id: UUID(), start: 1, count: 4)
    func offsets() -> [CGFloat] { (0..<4).map { (drag.offset(of: $0) / step * 100).rounded() / 100 } }
    check(drag.target == 1 && offsets() == [0, 0, 0, 0], "A drag starts where the shortcut is")
    drag.move(by: step * 0.4)
    check(drag.target == 1 && offsets() == [0, 0.4, 0, 0], "It follows the pointer")
    drag.move(by: step * 0.2)
    check(drag.target == 2 && offsets() == [0, 0.6, -1, 0], "Past half of the next row, that one makes room")
    drag.move(by: step * 9)
    check(drag.target == 3 && offsets() == [0, 2, -1, -1], "It does not leave the list")
    drag.move(by: -step * 9)
    check(drag.target == 0 && offsets() == [1, -1, 0, 0], "At either end")
    drag.move(by: step * 1.75)
    let dropped = drag.dropped()
    check(dropped.start == 2 && dropped.target == 2 && dropped.offset(of: 2) == drag.offset(of: 1) - step, "Dropped, nothing jumps on the screen")
}

/// The list that scrolls under a dragged shortcut. Its part in sight is 300 points tall, a little more than five rows.
@MainActor
func checkScrolling() {
    let ids = (0..<12).map { _ in UUID() }, step = ShortcutDrag.step
    let state = ShortcutDragState()
    var shown: [Int] = [], moved: [Int] = []
    state.height = 300
    func hold(_ pointer: CGFloat, from start: CGFloat = 30) {
        state.hold(at: 1, of: ids, from: start, to: pointer) { id in shown.append(ids.firstIndex(of: id)!) }
    }
    hold(100)
    check(state.isHeld && state.drag?.distance == 70 && state.hiddenRow == nil, "In the middle of the list nothing scrolls")
    state.top = -2 * step
    check(state.drag?.distance == 70 + 2 * step && state.drag?.target == 4, "When the list scrolls the shortcut stays under the pointer")
    hold(290)
    check(state.hiddenRow == 7, "Near the end the first row that is not all in sight is shown (\(state.hiddenRow ?? -1))")
    hold(10)
    check(state.hiddenRow == 1, "And near the start the last one before (\(state.hiddenRow ?? -1))")
    state.top = 0
    check(state.hiddenRow == -1, "Until there are no more")
    settle(0.5)
    check(shown.allSatisfy(ids.indices.contains), "A row that does not exist is never asked for \(shown)")
    hold(290); settle(0.5)
    check(shown.count >= 2, "It goes on while the pointer stays there \(shown)")
    state.drop { moved.append($1); _ = $0 }
    let count = shown.count
    settle(0.5)
    check(moved == [6] && !state.isHeld && state.drag?.distance == 0 && shown.count == count, "Dropped, everything stops \(moved)")
    hold(285, from: 290)
    check(state.hiddenRow == nil, "A shortcut taken near the end and moved away does not scroll")
    state.cancel(); state.drop { moved.append($1); _ = $0 }
    check(moved.count == 1 && !state.isHeld && state.drag?.distance == 0, "Taken away from the user, it goes back to its place")
}

/// When each click and key of the checks was sent.
@MainActor var sent: Set<Int> = []

/// Puts it with those of the user, in the queue that the app reads.
@MainActor
func send(_ event: NSEvent?) {
    guard let event else { return }
    sent.insert(Int(event.timestamp * 1_000_000))
    NSApp.postEvent(event, atStart: false)
}

/// Lets the app work with the clicks and the keys that it has received, as when it runs. Those of the user, who may be
/// writing meanwhile, are left out.
@MainActor
func run(_ seconds: TimeInterval) {
    let end = Date() + seconds
    while Date() < end {
        guard let event = NSApp.nextEvent(matching: .any, until: min(end, Date() + 0.02), inMode: .default, dequeue: true) else { continue }
        let isInput = [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(event.type)
        if !isInput || sent.contains(Int(event.timestamp * 1_000_000)) { NSApp.sendEvent(event) }
    }
}

/// Opens the window of the app, in front: run with --windows. Its clicks and keys do not come from the user.
@MainActor
func checkWindow(in folder: URL) throws {
    let names = ["Alfa", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliet", "Kilo", "Lima"]
    let model = try makeModel(names, in: folder)
    let main = MainWindow(model: model) {}
    let window = main.window
    // The menu gives ⌘Z to the window, or to the field where the cursor is.
    let menu = NSMenu(), edit = NSMenuItem()
    edit.submenu = NSMenu()
    for (action, key) in [("undo:", "z"), ("redo:", "Z")] { edit.submenu?.addItem(NSMenuItem(title: action, action: Selector(action), keyEquivalent: key)) }
    menu.addItem(edit)
    NSApp.mainMenu = menu
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    run(0.8)
    check(NSApp.keyWindow === window && window.firstResponder is NSTextView, "The window opens with the cursor in the search")
    let top = window.frame.height - window.contentLayoutRect.height
    /// The middle of a row, in the window.
    func place(_ row: Int, x: CGFloat = 200) -> CGPoint {
        CGPoint(x: x, y: window.frame.height - top - 4 - CapsuleStyle.height - 12 - CGFloat(row) * ShortcutDrag.step - CapsuleStyle.rowHeight / 2)
    }
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) {
        send(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        ))
        run(0.03)
    }
    func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
        // The menu gives the keys to the window in front, which may be one of the user by now.
        if NSApp.keyWindow !== window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            run(0.3)
        }
        send(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
        run(0.4)
    }
    func undo() { key("z", 6, .command) }
    func drag(from start: CGPoint, to end: CGPoint) {
        mouse(.leftMouseDown, start)
        for step in 1...12 {
            let part = CGFloat(step) / 12
            mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
        }
    }
    func shown() -> [String] { model.shortcuts.map(\.name) }
    var capsule: NSWindow? { NSApp.windows.first { $0 is FloatingCapsulePanel && $0.isVisible } }

    drag(from: place(0), to: place(2))
    check(shown() == names, "While it is dragged the saved order does not change")
    mouse(.leftMouseUp, place(2)); run(0.4)
    check(shown().prefix(4) == ["Bravo", "Charlie", "Alfa", "Delta"], "The first shortcut dragged on the third takes its place \(shown().prefix(4))")
    check(capsule == nil, "Dropping it does not run it")
    mouse(.leftMouseDown, place(1)); mouse(.leftMouseUp, place(1)); run(0.4)
    check(capsule != nil && shown().prefix(3) == ["Bravo", "Charlie", "Alfa"], "A click still runs a shortcut, and moves nothing")
    model.terminalCapsule.dismissCurrent()
    window.makeKey(); run(0.2)
    mouse(.leftMouseDown, place(1, x: 550)); mouse(.leftMouseUp, place(1, x: 550)); run(0.4)
    check(model.editor?.existing?.name == "Charlie", "So does the pencil of a row")
    model.finishEditing(); run(0.8)

    undo()
    check(shown() == names, "⌘Z brings back the order \(shown().prefix(4))")
    key("Z", 6, [.command, .shift])
    check(shown().prefix(3) == ["Bravo", "Charlie", "Alfa"], "⇧⌘Z puts it again")
    drag(from: place(0), to: place(1)); mouse(.leftMouseUp, place(1)); run(0.4)
    undo()
    check(shown().prefix(3) == ["Bravo", "Charlie", "Alfa"], "⌘Z takes back one move at a time \(shown().prefix(4))")
    undo()
    check(shown() == names, "Until the first one")
    key("x", 7); key("\u{7f}", 51)
    drag(from: place(0), to: place(1)); mouse(.leftMouseUp, place(1)); run(0.4)
    undo()
    check(shown() == names, "Also after writing in the search, whose text has steps of its own \(shown().prefix(4))")

    window.close(); window.makeKeyAndOrderFront(nil); run(0.4)
    drag(from: place(1), to: place(0)); mouse(.leftMouseUp, place(0)); run(0.4)
    check(shown().prefix(3) == ["Bravo", "Alfa", "Charlie"], "It works also after closing the window and opening it again \(shown().prefix(4))")
    undo()

    // The last row in sight, then lower and lower: the list scrolls by itself.
    drag(from: place(5), to: CGPoint(x: 200, y: 20))
    // The pointer stays still.
    run(2)
    mouse(.leftMouseUp, CGPoint(x: 200, y: 20)); run(0.4)
    check(shown().last == "Foxtrot", "At the edge of the window the list scrolls to its end \(shown().suffix(4))")
    undo()
    check(shown() == names, "And ⌘Z works there too")
    drag(from: place(4), to: CGPoint(x: 200, y: window.frame.height - top - 4 - CapsuleStyle.height - 12 - 10)); run(2)
    mouse(.leftMouseUp, CGPoint(x: 200, y: window.frame.height - top - 4 - CapsuleStyle.height - 12 - 10)); run(0.4)
    check(shown().first.map { $0 != "Alfa" } == true && shown().dropFirst().first == "Alfa", "And back to its start \(shown().prefix(3))")
    undo()

    model.delete(model.shortcuts[0]); run(0.5)
    check(model.deletedShortcut?.name == "Alfa" && shown().first == "Bravo", "Deleting says what went away")
    undo()
    check(shown() == names && model.deletedShortcut == nil, "⌘Z puts it back")
    model.delete(model.shortcuts[0]); run(0.5)
    let button = CGPoint(x: 560, y: CapsuleStyle.windowMargin + CapsuleStyle.height / 2)
    mouse(.leftMouseDown, button); mouse(.leftMouseUp, button); run(0.4)
    check(shown() == names && model.deletedShortcut == nil, "So does the button in the bar \(shown().prefix(3))")
    window.orderOut(nil)
}

@main
enum ShortcutListChecks {
    @MainActor
    static func main() throws {
        setvbuf(stdout, nil, _IONBF, 0)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShortcutListChecks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        UserDefaults.standard.set("it", forKey: AppLanguage.key)
        QuickSearchPreference.save(ShortcutHotKey(keyCode: 100, modifiers: [.command, .option, .control, .shift]), to: .standard)
        defer { UserDefaults.standard.removePersistentDomain(forName: "ShortcutListChecks") }
        if CommandLine.arguments.contains("--windows") {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApp.finishLaunching()
            for isAnimated in CommandLine.arguments.contains("--still") ? [false] : [true] {
                UserDefaults.standard.set(isAnimated, forKey: Motion.key)
                try checkWindow(in: folder)
            }
        } else {
            checkDrag()
            checkScrolling()
            try checkUndo(in: folder)
        }
        if failures > 0 { exit(1) }
    }
}
