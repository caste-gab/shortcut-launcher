import AppKit
import ShortcutCore
import SwiftUI

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

func shortcut(_ name: String, _ action: ShortcutAction = .convertFile, key: UInt16 = 0) -> ShortcutDefinition {
    ShortcutDefinition(
        name: name,
        action: action,
        hotKey: ShortcutHotKey(keyCode: key, modifiers: .command, keyLabel: "A")
    )
}

@MainActor
func settle(_ seconds: TimeInterval = 0.25) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

@MainActor
func press(_ keyCode: UInt16, _ characters: String = "", in panel: NSPanel) {
    panel.sendEvent(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
    )!)
    settle(0.1)
}

@MainActor
func openPanels() -> [NSPanel] {
    NSApplication.shared.windows.compactMap { $0 as? FloatingCapsulePanel }.filter(\.isVisible)
}

func checkRanking() {
    let all = [
        shortcut("Apri il terminale"),
        shortcut("Sito", .openWebsite(url: "https://example.com/terra")),
        shortcut("Interterra"),
        shortcut("Terminale veloce"),
        shortcut("Caffè")
    ]
    func names(_ query: String) -> [String] { quickSearchResults(all, matching: query).map(\.name) }
    check(names("") == all.map(\.name), "an empty search lists every shortcut in its usual order")
    check(
        names("ter") == ["Terminale veloce", "Apri il terminale", "Interterra", "Sito"],
        "names that start with the search come first, then words, then the rest"
    )
    check(names("  TERM ") == ["Terminale veloce", "Apri il terminale"], "case and outer spaces do not matter")
    check(names("caffe") == ["Caffè"], "accents do not matter")
    check(names("zzz").isEmpty, "a search without matches is empty")
}

@MainActor
func checkModel() {
    let all = (0..<9).map { shortcut("Voce \($0)") }
    let model = QuickSearchModel(shortcuts: all)
    check(model.selected?.name == "Voce 0", "the first result is ready to run")
    model.moveSelection(by: 1)
    check(model.selected?.name == "Voce 1", "the arrow moves to the next result")
    model.moveSelection(by: -2)
    check(model.selected?.name == "Voce 8", "moving above the first result reaches the last")
    model.moveSelection(by: 1)
    check(model.selected?.name == "Voce 0", "moving below the last result returns to the first")
    let tallest = model.size.height
    check(tallest == QuickSearchModel(shortcuts: Array(all.prefix(6))).size.height, "a long list stops growing and scrolls")
    model.moveSelection(by: 3)
    model.query = "voce 7"
    check(model.selected?.name == "Voce 7", "typing selects the best result")
    check(model.size.height < tallest && model.size.width == QuickSearchModel.width, "the height follows the results, the width does not")
    let large = QuickSearchModel(shortcuts: all, scale: CapsuleScale(value: 1.5))
    check(large.size == CGSize(width: 510, height: 66 + 6 * 60 + 9), "every part of a larger capsule grows")
    let fitting = CapsuleScale(chosen: 2, fitting: CGSize(width: 340, height: 370), in: CGSize(width: 1200, height: 555))
    check(fitting.value == 1.5, "on a small screen the capsule grows only as far as it stays in view")
    check(CapsuleScale(chosen: 0.8, fitting: CGSize(width: 340, height: 370), in: CGSize(width: 1200, height: 555)).value == 0.8, "a small capsule stays small")
    let tiny = CapsuleScale(value: 0.8)
    check(tiny(40) == 32 && abs(tiny.font(14) - 11.2) < 0.001 && tiny.font(11) == 10, "small text stops at 10 points, to stay readable")
    model.query = "niente"
    check(model.selected == nil && model.message == "Nessuna shortcut trovata", "no match is explained")
    model.moveSelection(by: 1)
    check(model.selected == nil, "the arrows do nothing without results")
    check(
        QuickSearchModel(shortcuts: []).message == "Non hai ancora creato shortcut",
        "an empty app is explained"
    )
}

/// Where the black capsule is on the screen, without its shadow and the empty part of its window.
@MainActor
func capsuleFrame(in panel: NSPanel, size: CGFloat = 1) -> CGRect {
    let view = panel.contentView!
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    let scale = CGFloat(image.pixelsWide) / view.bounds.width
    func isCapsule(_ x: Int, _ y: Int) -> Bool { (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.6 }
    let (middle, line) = (image.pixelsWide / 2, Int((TerminalCapsuleMetrics.shadowMargin + size * CapsuleStyle.height / 2) * scale))
    let columns = (0..<image.pixelsWide).filter { isCapsule($0, line) }
    let rows = (0..<image.pixelsHigh).filter { isCapsule(middle, $0) }
    let size = CGSize(width: CGFloat(columns.last! - columns.first! + 1) / scale, height: CGFloat(rows.last! - rows.first! + 1) / scale)
    return CGRect(
        x: panel.frame.minX + CGFloat(columns.first!) / scale, y: panel.frame.maxY - CGFloat(rows.last! + 1) / scale,
        width: size.width, height: size.height
    )
}

@MainActor
func checkPreference() {
    let suite = "QuickSearchChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(
        QuickSearchPreference.value(from: defaults).displayText == "⌘ ⇧ Spazio",
        "the quick search starts with Shift+Command+Space"
    )
    let chosen = ShortcutHotKey(keyCode: 3, modifiers: [.control, .option], keyLabel: "F")
    QuickSearchPreference.save(chosen, to: defaults)
    check(
        QuickSearchPreference.value(from: defaults).displayText == chosen.displayText,
        "the chosen hotkey is remembered"
    )
    defaults.set(Data("rotto".utf8), forKey: QuickSearchPreference.key)
    check(
        QuickSearchPreference.value(from: defaults) == QuickSearchPreference.defaultHotKey,
        "an unreadable preference returns to the default"
    )
}

@MainActor
func checkCoordinator() {
    let area = NSScreen.main!.visibleFrame
    var pointer = CGPoint(x: area.midX, y: area.midY)
    let coordinator = QuickSearchCoordinator(pointerLocation: { pointer })
    let all = [shortcut("Musica"), shortcut("Progetti"), shortcut("Browser")]
    var ran: [String] = []
    var panelsWhileRunning = -1
    func toggle() {
        coordinator.toggle(shortcuts: all) { id in
            panelsWhileRunning = openPanels().count
            ran.append(all.first { $0.id == id }!.name)
        }
        settle()
    }

    // Checked before the run loop turns: letters typed right after the hotkey must not be lost.
    coordinator.toggle(shortcuts: all) { _ in }
    check(openPanels().first?.firstResponder is NSTextView, "the search field has the keyboard at once")
    coordinator.close()

    toggle()
    guard let panel = openPanels().first else { fatalError("FAIL: the capsule opens") }
    let visible = capsuleFrame(in: panel)
    check(
        abs(visible.midX - pointer.x) < 1 && visible.maxY < pointer.y && pointer.y - visible.maxY < 30,
        "the capsule opens at the pointer"
    )
    check(!panel.styleMask.isDisjoint(with: .nonactivatingPanel), "the capsule leaves the current app in front")

    press(125, in: panel)
    press(36, "\r", in: panel)
    check(ran == ["Progetti"], "arrow and Return run the chosen shortcut")
    check(panelsWhileRunning == 0, "the capsule closes before the shortcut runs")

    toggle()
    let second = openPanels()[0]
    let before = capsuleFrame(in: second)
    second.fieldEditor(true, for: nil)?.window?.makeKey()
    (second.firstResponder as? NSTextView)?.insertText("bro", replacementRange: NSRange(location: 0, length: 0))
    settle(0.4)
    let after = capsuleFrame(in: second)
    check(
        after.height < before.height && after.maxY == before.maxY && after.minX == before.minX && after.width == before.width,
        "typing changes the height, never the width or the place of the field"
    )
    press(76, "\u{3}", in: second)
    check(ran == ["Progetti", "Browser"], "typing and Enter run the match")

    toggle()
    press(53, "\u{1b}", in: openPanels()[0])
    check(openPanels().isEmpty && ran.count == 2, "Esc closes without running anything")
    toggle()
    toggle()
    check(openPanels().isEmpty, "the same hotkey closes the open capsule")
    toggle()
    openPanels()[0].resignKey()
    settle()
    check(openPanels().isEmpty, "clicking elsewhere closes the capsule")

    let large = QuickSearchCoordinator(pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, size: { 1.5 })
    large.toggle(shortcuts: all) { _ in }
    settle()
    let grown = capsuleFrame(in: openPanels()[0], size: 1.5)
    let font = (openPanels()[0].firstResponder as? NSTextView)?.font?.pointSize
    check(abs(grown.width - 1.5 * before.width) <= 1 && abs(grown.height - 1.5 * before.height) <= 1 && font == 21, "the size chosen in Settings applies to the quick search, text included \(grown.size) \(font ?? 0)")
    large.close()

    pointer = CGPoint(x: area.maxX - 1, y: area.minY + 1)
    toggle()
    let corner = openPanels()[0].frame.insetBy(dx: QuickSearchModel.shadowMargin, dy: QuickSearchModel.shadowMargin)
    check(area.contains(corner), "at a screen corner the capsule stays visible")
    coordinator.close()
}

/// The bounce must not make the user wait, nor leave the capsule in another place.
@MainActor
func checkBounce() {
    let area = NSScreen.main!.visibleFrame
    func open(animated: Bool, after seconds: TimeInterval) -> CGRect {
        UserDefaults.standard.set(animated, forKey: Motion.key)
        let coordinator = QuickSearchCoordinator(pointerLocation: { CGPoint(x: area.midX, y: area.midY) }, size: { 1 })
        coordinator.toggle(shortcuts: [shortcut("Musica")]) { _ in }
        check(openPanels().first?.firstResponder is NSTextView, "the keyboard is ready at once (animated: \(animated))")
        settle(seconds)
        defer { coordinator.close() }
        return capsuleFrame(in: openPanels()[0])
    }
    let still = open(animated: false, after: 0.2)
    let bounced = open(animated: true, after: 1.2)
    check(still == bounced, "after the bounce the capsule is exactly where it would be without it")
    UserDefaults.standard.removeObject(forKey: Motion.key)
}

/// Counts the keys that reach a window.
final class KeyCountingWindow: NSWindow {
    var keys = 0
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown { keys += 1 }
        super.sendEvent(event)
    }
}

@MainActor
func checkRecorder() {
    let window = KeyCountingWindow(contentRect: CGRect(x: 0, y: 0, width: 80, height: 60), styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.orderFrontRegardless()
    func type(
        _ keyCode: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags,
        _ kind: NSEvent.EventType = .keyDown
    ) {
        let application = NSApplication.shared
        application.postEvent(NSEvent.keyEvent(
            with: kind, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        )!, atStart: false)
        // A marker behind the key tells when the key has been handled, however busy the Mac is.
        application.postEvent(NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, subtype: 0, data1: 0, data2: 0
        )!, atStart: false)
        while let event = application.nextEvent(
            matching: .any, until: Date().addingTimeInterval(5), inMode: .default, dequeue: true
        ), event.type != .applicationDefined { application.sendEvent(event) }
    }

    let recorder = HotKeyRecorder()
    var ended: [String] = []
    func start() { recorder.start { ended.append($0?.displayText ?? "annullata") } }
    start()
    check(recorder.isRecording, "choosing a hotkey waits for the keys")
    type(3, "f", [.control, .option])
    check(ended == ["⌥ ⌃ F"] && !recorder.isRecording, "the pressed combination is recorded once")
    type(3, "f", [.control, .option])
    check(ended.count == 1 && window.keys == 1, "only the keys pressed after the choice reach the app")
    start()
    type(53, "\u{1b}", [])
    check(ended.last == "annullata" && !recorder.isRecording, "Esc keeps the current hotkey")

    var listening: [Bool] = []
    func listen() {
        listening = []
        recorder.start(in: window, onListening: { listening.append($0) }) {
            ended.append($0?.displayText ?? "annullata")
        }
    }
    listen()
    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
    check(recorder.isRecording, "another window taking the keyboard for a moment does not stop the choice")
    for (flags, keyCode, held) in [
        (NSEvent.ModifierFlags.option, UInt16(58), "⌥ …"),
        ([.option, .control], 59, "⌥ ⌃ …"),
        ([.option, .control, .command], 55, "⌘ ⌥ ⌃ …")
    ] {
        type(keyCode, "", flags, .flagsChanged)
        check(
            recorder.isRecording && recorder.title == held && recorder.held.symbols.joined(separator: " ") + " …" == held,
            "the held keys are shown: \(held)"
        )
    }
    type(40, "k", [.option, .control, .command])
    check(ended.last == "⌘ ⌥ ⌃ K", "three modifiers and a key are recorded together")
    listen()
    check(recorder.title == "Premi la combinazione…" && recorder.held.isEmpty, "a new choice starts without held keys")
    type(40, "K", [.option, .control, .command, .shift])
    check(ended.last == "⌘ ⌥ ⌃ ⇧ K", "all four modifiers are accepted")

    listen()
    let application = NSApplication.shared
    NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: application)
    check(listening == [true, false], "in another app the existing hotkeys work again")
    NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: application)
    check(listening == [true, false, true] && recorder.isRecording, "coming back continues the choice")
    window.close()
    check(ended.last == "annullata" && listening.last == false, "closing the window stops the choice")
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    checkRanking()
    checkModel()
    checkPreference()
    checkRecorder()
    checkBounce()
    // The places are measured without the bounce, which has a check of its own.
    UserDefaults.standard.set(false, forKey: Motion.key)
    checkCoordinator()
    UserDefaults.standard.removeObject(forKey: Motion.key)
}
