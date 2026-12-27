import AppKit
import ShortcutCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

/// Presses a key equivalent in the visible capsule, exactly as a user would.
@MainActor
func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) async throws -> Bool {
    try await Task.sleep(for: .milliseconds(200))
    guard let panel = NSApplication.shared.windows.compactMap({ $0 as? NSPanel }).first(where: \.isVisible),
          let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
          ) else { return false }
    return panel.performKeyEquivalent(with: event)
}

@MainActor
var visiblePanel: NSPanel? {
    NSApplication.shared.windows.compactMap { $0 as? NSPanel }.first(where: \.isVisible)
}

/// Sends Escape through the window's normal event path.
@MainActor
func pressEscape() {
    guard let panel = visiblePanel, let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: panel.windowNumber,
        context: nil,
        characters: "\u{1b}",
        charactersIgnoringModifiers: "\u{1b}",
        isARepeat: false,
        keyCode: 53
    ) else { return }
    panel.sendEvent(event)
}

/// The strongest opacity along the window border: anything visible there looks like a cut-off shadow.
@MainActor
func strongestBorderOpacity(of view: NSView) -> CGFloat {
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 1 }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    var strongest: CGFloat = 0
    for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
        for y in [0, bitmap.pixelsHigh - 1] {
            strongest = max(strongest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 1)
        }
    }
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
        for x in [0, bitmap.pixelsWide - 1] {
            strongest = max(strongest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 1)
        }
    }
    return strongest
}

@MainActor
func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) async throws -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    while !condition() {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
        try await Task.sleep(for: .milliseconds(20))
    }
    return true
}

/// The session text shown in the visible capsule.
@MainActor
var visibleTranscript: TerminalTranscriptScrollView? {
    func find(in view: NSView) -> TerminalTranscriptScrollView? {
        (view as? TerminalTranscriptScrollView) ?? view.subviews.lazy.compactMap(find).first
    }
    return visiblePanel?.contentView.flatMap(find)
}

/// Types in the focused field and presses Return.
@MainActor
func run(_ command: String) async throws {
    try await Task.sleep(for: .milliseconds(200))
    guard let editor = visiblePanel?.firstResponder as? NSTextView, editor.isEditable else {
        fatalError("FAIL: the command field is not focused before typing \(command)")
    }
    editor.insertText(command, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    _ = try await press("\r", keyCode: 36)
}

@MainActor
@main
enum TerminalOutputToastChecks {
    static func main() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let runner = TerminalCommandRunner()
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        // MARK: Session model

        var requests: [TerminalCommandRequest] = []
        let session = TerminalCommandCapsuleModel(
            initialCommand: "printf 'old draft'",
            onSubmit: { requests.append($0) }
        )
        check(
            session.command == "printf 'old draft'" && session.state == .input(errorMessage: nil) && requests.isEmpty,
            "a saved command opens as a draft without running"
        )
        session.submit()
        session.submit()
        check(
            requests.map(\.command) == ["printf 'old draft'"] && session.state == .running && session.command.isEmpty,
            "Return runs the exact command once, even when pressed twice"
        )
        check(requests[0].workingDirectory == home, "a session starts in the home folder")
        session.finish(with: .finished(try runner.run("cd /usr; printf 'first output'")))
        check(
            session.state == .input(errorMessage: nil) && session.workingDirectory == "/usr",
            "after a command the capsule is ready for the next one"
        )
        session.command = "ls"
        session.submit()
        check(
            requests.count == 2 && requests[1].workingDirectory == "/usr",
            "the next command runs in the folder the previous one left"
        )
        check(
            session.transcript?.text.string == "› printf 'old draft'\nfirst output\nusr › ls",
            "the session keeps previous commands, their output, and the folder of each command"
        )
        session.interrupt()
        session.interrupt()
        check(
            session.state == .interrupting && requests[1].interruption.wasRequested,
            "a running command can be interrupted"
        )
        session.finish(with: .failed("no shell"))
        check(
            session.state == .input(errorMessage: nil) && session.workingDirectory == "/usr"
                && session.transcript?.text.string.hasSuffix("Impossibile avviare il comando: no shell") == true,
            "a launch failure is shown and the session goes on"
        )
        session.command = " \t"
        session.submit()
        if case .input(let errorMessage) = session.state {
            check(errorMessage != nil && requests.count == 2, "a blank command is refused with a message")
        } else {
            check(false, "a blank command is refused with a message")
        }
        session.command = "clear"
        session.submit()
        check(
            session.transcript == nil && session.workingDirectory == "/usr" && requests.count == 2,
            "clear empties the session text and keeps its folder"
        )
        var exits = 0
        session.onExit = { exits += 1 }
        session.command = "exit"
        session.submit()
        check(exits == 1 && requests.count == 2, "exit closes the session")

        let results = TerminalCommandCapsuleModel(initialCommand: "", onSubmit: { _ in })
        func record(_ command: String) throws -> String {
            results.command = command
            results.submit()
            results.finish(with: .finished(try runner.run(command)))
            return results.transcript?.text.string ?? ""
        }
        let mixed = try record("printf 'stdout'; printf 'stderr' >&2; exit 7")
        check(
            mixed.hasSuffix("\nstdout\nstderr\nTerminato con codice 7."),
            "output, errors, and a failing exit code are all shown"
        )
        let silent = try record(":")
        check(silent.hasSuffix("\n› :\nNessun output."), "a silent command is confirmed")
        let truncated = try record("printf '%*s' 1100000 '' | tr ' ' O")
        check(
            truncated.hasSuffix("Output troncato: limite 1 MiB per flusso."),
            "truncated output is reported"
        )
        _ = try record("printf '%*s' 1100000 '' | tr ' ' P")
        let bounded = try record("printf '%*s' 1100000 '' | tr ' ' Q")
        check(
            results.entries.count < 5 && bounded.utf16.count < 2_200_000 && bounded.contains("QQQ"),
            "a session with huge output drops the oldest commands and keeps the latest"
        )
        for index in 0..<60 { _ = try record("exit \(index % 2)") ; if index == 0 { results.command = "" } }
        check(results.entries.count == 50, "a session keeps the last 50 commands")

        let formatting = TerminalTranscriptScrollView()
        formatting.show(TerminalTranscript(entries: results.entries, metrics: results.metrics))
        check(
            !formatting.textView.writablePasteboardTypes.contains(.rtf)
                && formatting.textView.isSelectable && !formatting.textView.isEditable,
            "session text can be selected and copies as plain text"
        )

        // MARK: Commands of before

        let history = TerminalHistory()
        func newSession(draft: String = "") -> TerminalCommandCapsuleModel {
            TerminalCommandCapsuleModel(initialCommand: draft, history: history, onSubmit: { _ in })
        }
        func submit(_ command: String, in session: TerminalCommandCapsuleModel) {
            session.command = command
            session.submit()
            session.finish(with: .failed(""))
        }
        let first = newSession()
        check(first.recall(by: -1) && first.command.isEmpty, "without commands the arrow does nothing, and does not reach the text")
        for command in ["ls", " pwd ", "pwd", "clear", "  ", "echo ciao"] { submit(command, in: first) }
        first.command = "git st"
        func recalled(_ steps: Int..., in session: TerminalCommandCapsuleModel) -> [String] {
            steps.map { _ = session.recall(by: $0); return session.command }
        }
        check(
            recalled(-1, -1, -1, -1, in: first) == ["echo ciao", "pwd", "ls", "ls"],
            "the up arrow goes back through the commands, once for each one that is repeated"
        )
        check(
            recalled(1, 1, 1, 1, in: first) == ["pwd", "echo ciao", "git st", "git st"],
            "the down arrow comes back to what the user was writing"
        )
        _ = recalled(-1, -1, in: first)
        submit(first.command, in: first)
        check(recalled(-1, -1, in: first) == ["pwd", "echo ciao"], "a command that is used again is the last one")
        let second = newSession(draft: "make")
        check(
            recalled(-1, 1, in: second) == ["pwd", "make"],
            "a new session remembers the commands of the others, and keeps its draft"
        )
        second.command = "sleep 9"
        second.submit()
        check(!second.recall(by: -1), "while a command runs there is nothing to write")
        for index in 0..<300 { history.add("comando \(index)") }
        check(history.commands.count == 200 && history.commands.last == "comando 299", "only the last 200 commands are kept")

        // MARK: Size

        let compact = TerminalCapsuleMetrics(scale: 1)
        let doubled = TerminalCapsuleMetrics(scale: 2)
        func transcript(_ command: String, _ metrics: TerminalCapsuleMetrics) throws -> TerminalTranscript {
            TerminalTranscript(
                entries: [TerminalSessionEntry(
                    folder: home,
                    command: command,
                    outcome: .finished(try runner.run(command))
                )],
                metrics: metrics
            )
        }
        let bar = compact.size(for: nil)
        let shortSession = compact.size(for: try transcript("echo one", compact))
        let longSession = compact.size(for: try transcript("printf '%*s' 1100000 '' | tr ' ' O", compact))
        check(bar.width <= 380 && bar.height <= 48, "an empty session is only a small bar")
        check(
            doubled.size(for: nil) == CGSize(width: bar.width * 2, height: bar.height * 2),
            "the capsule size follows the chosen scale"
        )
        check(
            shortSession.height < 110 && shortSession.height < longSession.height
                && longSession.height == compact.tallestHeight && longSession.height <= 210,
            "the capsule grows with the session up to a limit"
        )

        // MARK: Position

        let screen = CGRect(x: 0, y: 50, width: 1400, height: 800)
        let centered = TerminalCapsulePlacement(pointer: CGPoint(x: 700, y: 500), visibleFrame: screen)
        let centeredBar = centered.frame(for: bar, tallest: compact.tallestHeight)
        let centeredOutput = centered.frame(for: longSession, tallest: compact.tallestHeight)
        check(
            centeredBar.midX == 700 && centeredBar.maxY < 500 && centeredBar.maxY > 480,
            "the capsule opens right below the pointer"
        )
        check(
            centeredOutput.maxY == centeredBar.maxY && centeredOutput.minX == centeredBar.minX,
            "output grows downward from the same place"
        )
        let low = TerminalCapsulePlacement(pointer: CGPoint(x: 700, y: 120), visibleFrame: screen)
        let lowBar = low.frame(for: bar, tallest: compact.tallestHeight)
        let lowOutput = low.frame(for: longSession, tallest: compact.tallestHeight)
        check(
            lowBar.minY > 120 && lowOutput.minY == lowBar.minY,
            "near the bottom of the screen the capsule opens above the pointer and grows upward"
        )
        let corners = [(0.0, 50.0), (1400.0, 50.0), (0.0, 850.0), (1400.0, 850.0)].map { CGPoint(x: $0.0, y: $0.1) }
        check(
            corners.allSatisfy { corner in
                [compact, doubled].allSatisfy { metrics in
                    [metrics.barHeight, metrics.tallestHeight].allSatisfy { height in
                        let frame = TerminalCapsulePlacement(pointer: corner, visibleFrame: screen)
                            .frame(for: CGSize(width: metrics.width, height: height), tallest: metrics.tallestHeight)
                        return screen.contains(frame) && !frame.contains(corner)
                    }
                }
            },
            "in every screen corner the capsule stays fully visible and clear of the pointer"
        )

        // MARK: Real use

        func capsuleFrame() -> CGRect {
            visiblePanel?.frame.insetBy(
                dx: TerminalCapsuleMetrics.shadowMargin,
                dy: TerminalCapsuleMetrics.shadowMargin
            ) ?? .zero
        }
        let mainScreen = NSScreen.main!.visibleFrame
        let firstPointer = CGPoint(x: mainScreen.midX - 100, y: mainScreen.midY + 100)
        let secondPointer = CGPoint(x: mainScreen.midX + 150, y: mainScreen.midY + 200)
        var pointer = firstPointer

        @MainActor
        func launch(_ request: TerminalCommandRequest, in coordinator: TerminalCommandCapsuleCoordinator) {
            Task {
                let result = try await Task.detached {
                    try TerminalCommandRunner().run(
                        request.command,
                        in: request.workingDirectory,
                        interruption: request.interruption
                    )
                }.value
                coordinator.show(result)
            }
        }
        let coordinator = TerminalCommandCapsuleCoordinator(
            scale: { 1 },
            pointerLocation: { pointer },
            outputDuration: .milliseconds(300)
        )
        func open(draft: String = "") {
            coordinator.prompt(initialCommand: draft) { launch($0, in: coordinator) }
        }
        func shows(_ text: String) -> Bool {
            visibleTranscript?.textView.string.contains(text) == true
        }

        // Checked before the run loop turns: letters typed right after the hotkey must not be lost.
        for isAnimated in [false, true] {
            UserDefaults.standard.set(isAnimated, forKey: Motion.key)
            open()
            check(visiblePanel?.firstResponder is NSTextView, "the capsule has the keyboard at once (animated: \(isAnimated))")
            try await Task.sleep(for: .milliseconds(700))
            check(visiblePanel?.firstResponder is NSTextView, "and keeps it (animated: \(isAnimated))")
            coordinator.dismissCurrent()
        }
        UserDefaults.standard.removeObject(forKey: Motion.key)

        open()
        let panel = visiblePanel!
        let openedFrame = capsuleFrame()
        check(
            openedFrame.midX == firstPointer.x && openedFrame.maxY < firstPointer.y
                && openedFrame.maxY > firstPointer.y - 20,
            "activating the shortcut opens the capsule at the pointer"
        )
        check(!panel.hidesOnDeactivate, "the capsule stays visible when another app becomes active")
        check(
            panel.isKeyWindow
                && NSWorkspace.shared.frontmostApplication?.processIdentifier
                    != ProcessInfo.processInfo.processIdentifier,
            "the capsule takes the keyboard without bringing the whole app forward"
        )
        check(
            panel.contentView?.acceptsFirstMouse(for: nil) == true,
            "the first click on the capsule reaches its buttons"
        )
        try await Task.sleep(for: .milliseconds(200))
        check(
            strongestBorderOpacity(of: panel.contentView!) < 0.01,
            "the capsule shadow is not cut by the window border"
        )

        pointer = secondPointer
        try await run("cd /usr; echo first-result")
        let firstShown = try await waitUntil(5) { shows("\nfirst-result") }
        check(firstShown, "the output appears in the capsule")
        try await run("pwd")
        let secondShown = try await waitUntil(5) { shows("usr › pwd\n/usr") }
        check(
            secondShown && shows("first-result"),
            "a second command runs in the same capsule, folder, and history"
        )
        check(
            visiblePanel === panel && capsuleFrame().midX == openedFrame.midX && capsuleFrame().maxY == openedFrame.maxY,
            "the session grows in place even if the pointer has moved"
        )
        try await Task.sleep(for: .milliseconds(900))
        check(visiblePanel === panel && panel.isKeyWindow, "an open session does not close by itself")

        try await run("for i in {1..200}; do echo line-$i; done")
        let longShown = try await waitUntil(5) { shows("line-200") }
        try await Task.sleep(for: .milliseconds(300))
        let textView = visibleTranscript!.textView
        let commandStart = (textView.string as NSString).range(of: "usr › for i in")
        let commandRect = panel.convertFromScreen(
            textView.firstRect(forCharacterRange: NSRange(location: commandStart.location, length: 3), actualRange: nil)
        )
        let viewport = visibleTranscript!.convert(visibleTranscript!.bounds, to: nil)
        check(
            longShown && viewport.insetBy(dx: -1, dy: -1).contains(commandRect),
            "long output is shown from its command"
        )
        check(
            strongestBorderOpacity(of: panel.contentView!) < 0.01,
            "the shadow of a long session is not cut either"
        )

        coordinator.prompt(initialCommand: "ignored", onSubmit: { _ in })
        check(
            app.windows.compactMap({ $0 as? NSPanel }).filter(\.isVisible) == [panel] && shows("line-200"),
            "activating the shortcut again returns to the open session"
        )

        // Closing while a command runs, then coming back.
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        try await run("touch '\(marker.path)'; sleep 6; true")
        let started = try await waitUntil(5) { FileManager.default.fileExists(atPath: marker.path) }
        check(started, "a long command starts")
        pressEscape()
        check(visiblePanel == nil, "Escape closes the capsule while a command is running")
        open()
        let sessionIsBack = try await waitUntil(2) { shows("line-200") }
        check(
            capsuleFrame().midX == secondPointer.x && sessionIsBack,
            "reopening during a command brings the session back at the pointer"
        )
        let interruptPressed = try await press(".", keyCode: 47, modifiers: .command)
        let interrupted = try await waitUntil(3) { shows("Comando interrotto.") }
        check(interruptPressed && interrupted, "the reopened command can be interrupted")
        try await run("pwd")
        let continued = try await waitUntil(5) { shows("Comando interrotto.\nusr › pwd\n/usr") }
        check(continued, "the session goes on after an interruption")

        // A closed window may stay in memory: it must not take the cursor from the one that replaced it.
        try await run("sleep 6; true")
        try await Task.sleep(for: .milliseconds(100))
        let closedPanel = visiblePanel
        pressEscape()
        open()
        _ = try await press(".", keyCode: 47, modifiers: .command)
        let endedAfterReopening = try await waitUntil(3) { shows("sleep 6; true\nComando interrotto.") }
        try await Task.sleep(for: .milliseconds(300))
        check(
            endedAfterReopening && closedPanel !== visiblePanel
                && (visiblePanel?.firstResponder as? NSTextView)?.isEditable == true,
            "the reopened capsule keeps the cursor when its command ends"
        )

        // A result that arrives after closing.
        pointer = CGPoint(x: mainScreen.midX, y: mainScreen.midY + 150)
        try await run("sleep 0.6; echo late-result")
        pressEscape()
        let lateShown = try await waitUntil(5) { shows("late-result") }
        check(lateShown && visiblePanel?.isKeyWindow == false, "a late result appears without taking the keyboard")
        pointer = CGPoint(x: capsuleFrame().midX, y: capsuleFrame().midY)
        try await Task.sleep(for: .milliseconds(800))
        check(visiblePanel != nil, "a late result stays while the pointer is on it")
        pointer = CGPoint(x: -10_000, y: -10_000)
        let lateClosed = try await waitUntil(3) { visiblePanel == nil }
        pointer = firstPointer
        check(lateClosed, "a late result closes by itself after the pointer leaves")

        open()
        try await Task.sleep(for: .milliseconds(300))
        check(visiblePanel != nil && visibleTranscript == nil, "a new session starts empty")
        try await run("sleep 0.6; echo picked-up")
        pressEscape()
        _ = try await waitUntil(5) { shows("picked-up") }
        check(visiblePanel?.isKeyWindow == false, "the second late result does not take the keyboard either")
        visiblePanel?.makeKey()
        try await Task.sleep(for: .milliseconds(900))
        check(shows("picked-up"), "clicking a late result keeps its session open")
        try await run("exit")
        check(visiblePanel == nil, "typing exit closes the capsule")

        /// Through the window, like a real key.
        func pressArrow(up isUp: Bool) async throws {
            guard let panel = visiblePanel else { return }
            let character = String(UnicodeScalar(isUp ? NSUpArrowFunctionKey : NSDownArrowFunctionKey)!)
            panel.sendEvent(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: isUp ? 126 : 125
            )!)
            try await Task.sleep(for: .milliseconds(150))
        }
        var field: NSTextView? { visiblePanel?.firstResponder as? NSTextView }
        open()
        try await Task.sleep(for: .milliseconds(300))
        // At once, like who writes fast: the field and what Return runs must stay the same.
        field?.insertText("bozza", replacementRange: NSRange(location: 0, length: 0))
        try await pressArrow(up: true)
        check(
            field?.string == "sleep 0.6; echo picked-up" && field?.selectedRange() == NSRange(location: 25, length: 0),
            "in a new capsule the up arrow writes the last command, with the cursor after it \(field?.string ?? "-") \(field?.selectedRange() ?? NSRange())"
        )
        field?.insertText("!", replacementRange: field!.selectedRange())
        try await Task.sleep(for: .milliseconds(100))
        try await pressArrow(up: true)
        check(field?.string == "sleep 0.6; echo late-result", "it can be changed, and the arrow goes on to the one before")
        try await pressArrow(up: false)
        try await pressArrow(up: false)
        check(
            field?.string == "bozza" && field?.selectedRange() == NSRange(location: 5, length: 0),
            "the down arrow brings back what was there"
        )
        try await pressArrow(up: true)
        _ = try await press("\r", keyCode: 36)
        let ranAgain = try await waitUntil(5) { shows("\npicked-up") }
        check(ranAgain, "Return runs a command of before")
        coordinator.dismissCurrent()

        open()
        try await Task.sleep(for: .milliseconds(200))
        let closeButton = CGPoint(
            x: TerminalCapsuleMetrics.shadowMargin + compact.width - 56,
            y: TerminalCapsuleMetrics.shadowMargin + compact.barHeight / 2
        )
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            visiblePanel?.sendEvent(NSEvent.mouseEvent(
                with: type,
                location: closeButton,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: visiblePanel!.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )!)
        }
        let closedByButton = try await waitUntil(2) { visiblePanel == nil }
        check(closedByButton, "clicking the X closes the capsule")

        // MARK: Size preview

        var chosenScale: CGFloat = 1
        let sizeCoordinator = TerminalCommandCapsuleCoordinator(
            scale: { chosenScale },
            pointerLocation: { pointer },
            previewDuration: .milliseconds(300)
        )
        sizeCoordinator.previewSize()
        let previewPanel = visiblePanel
        let previewFrame = previewPanel?.frame ?? .zero
        check(
            previewPanel?.isKeyWindow == false && previewPanel?.ignoresMouseEvents == true,
            "the size preview takes neither the keyboard nor clicks meant for Settings"
        )
        chosenScale = 2
        sizeCoordinator.previewSize()
        check(
            visiblePanel === previewPanel
                && visiblePanel!.frame.width > previewFrame.width
                && visiblePanel!.frame.midX == previewFrame.midX
                && visiblePanel!.frame.maxY == previewFrame.maxY,
            "the visible preview resizes in place"
        )
        let previewClosed = try await waitUntil(2) { visiblePanel == nil }
        check(previewClosed, "the size preview closes by itself")
        sizeCoordinator.previewSize()
        var commandAfterPreview: String?
        sizeCoordinator.prompt(initialCommand: "printf real") { commandAfterPreview = $0.command }
        _ = try await press("\r", keyCode: 36)
        check(commandAfterPreview == "printf real", "activating the shortcut replaces the size preview")
        chosenScale = 1
        let widthBefore = visiblePanel!.frame.width
        sizeCoordinator.previewSize()
        check(visiblePanel!.frame.width < widthBefore, "an open session follows the size chosen in Settings")
        sizeCoordinator.dismissCurrent()
    }
}
