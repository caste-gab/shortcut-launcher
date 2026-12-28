import AppKit
import ShortcutCore
import simd
import SwiftUI

// Without arguments nothing appears on the screen: the time is made up, and a minute lasts a moment.
// With --windows it opens the introduction for real, and presses real keys.

nonisolated(unsafe) var failures = 0
func check(_ condition: Bool, _ message: String) {
    print("\(condition ? "PASS" : "FAIL"): \(message)")
    if !condition { failures += 1 }
}

let screen = CGSize(width: 1512, height: 982)
/// The same keyboard on every Mac.
let american = MacKeyboard(named: "com.apple.keylayout.US", isEuropean: false)!
let applications = ["Calculator", "Calendar", "Notes"].map {
    InstalledApplication(name: $0, url: URL(fileURLWithPath: "/System/Applications/\($0).app"))
} + [InstalledApplication(name: "Calibrator", url: URL(fileURLWithPath: "/Applications/Calibrator.app"))]

@MainActor
func makeIntroduction(
    _ size: CGSize = screen, shortcuts: [ShortcutDefinition] = [], isCalm: Bool = false
) -> Introduction {
    let introduction = Introduction(
        layout: IntroductionLayout(size: size), shortcuts: shortcuts, applications: applications,
        options: SearchOptions.value(from: UserDefaults(suiteName: "IntroductionChecks")!),
        quickSearch: QuickSearchPreference.defaultHotKey, startsAtLogin: false, isCalm: isCalm, keyboard: american
    )
    introduction.begin()
    return introduction
}

@MainActor
func run(_ introduction: Introduction, _ seconds: Double, each: () -> Void = {}) {
    for _ in 0..<Int((seconds * 60).rounded()) {
        introduction.step(by: 1.0 / 60)
        each()
    }
}

/// Until something happens, or a minute has passed.
@MainActor
func run(_ introduction: Introduction, until isDone: () -> Bool) {
    for _ in 0..<3600 where !isDone() { introduction.step(by: 1.0 / 60) }
}

@MainActor
func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = [], isUp: Bool = false) -> NSEvent {
    NSEvent.keyEvent(
        with: isUp ? .keyUp : .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
    )!
}

@MainActor
func checkWhoSeesIt() {
    let name = "IntroductionChecks"
    let defaults = UserDefaults(suiteName: name)!
    func start(hasBeenUsed: Bool) -> Bool { IntroductionPreference.isNeeded(in: defaults, hasBeenUsed: hasBeenUsed) }
    defaults.removePersistentDomain(forName: name)
    check(start(hasBeenUsed: false), "Who has just installed the app sees the introduction")
    check(start(hasBeenUsed: true), "If the app closes halfway, it is there again the next time")
    IntroductionPreference.finish(in: defaults)
    check(!start(hasBeenUsed: false) && !start(hasBeenUsed: true), "Once finished or skipped it does not come back")
    defaults.removePersistentDomain(forName: name)
    check(!start(hasBeenUsed: true), "Who updates the app does not see it")
    check(!start(hasBeenUsed: false), "Not even later, after deleting everything")
    defaults.removePersistentDomain(forName: name)
}

@MainActor
func checkKeys() {
    let introduction = makeIntroduction()
    check(introduction.stage == .arrival && introduction.hotKey.displayText == "⌥ \(tr("Spazio"))", "It starts with the keys that fall, and asks for ⌥ Space")
    check(introduction.keyDown(key(49, " ", .option)) && introduction.stage == .arrival, "Until it asks, the keys do nothing")
    run(introduction) { introduction.stage == .press }
    check(introduction.now < 3.5 && !introduction.title.isEmpty, "It asks after \(String(format: "%.1f", introduction.now)) seconds")

    introduction.hold(.option)
    run(introduction, 0.2)
    check(introduction.desk.option.dip > 0.9 && introduction.desk.space.dip < 0.05, "The key on the desk goes down with the real one")
    introduction.hold([])
    run(introduction, 0.4)
    check(introduction.desk.option.dip < 0.1, "And comes up with it")
    _ = introduction.keyDown(key(49, " "))
    run(introduction, 0.12)
    check(introduction.stage == .press && introduction.desk.space.dip > 0.7, "Space alone only goes down")
    introduction.keyUp(key(49, " ", isUp: true))
    run(introduction, 0.4)
    check(introduction.desk.space.dip < 0.1, "And comes up")
    introduction.hold([.option, .command])
    _ = introduction.keyDown(key(49, " ", [.option, .command]))
    check(introduction.stage == .press, "Another combination is not that one")
    introduction.hold(.option)
    _ = introduction.keyDown(key(49, " ", .option))
    check(introduction.stage == .opening, "The two keys together open the search")
    check(!introduction.isCapsuleShown, "Which appears when the keys have become it")
    run(introduction) { introduction.isCapsuleShown }
    let center = introduction.desk.seen(introduction.desk.space.pose.place), field = introduction.layout.place(of: CGPoint(x: introduction.layout.field.midX, y: introduction.layout.field.midY))
    check(simd_distance(center, field) < 0.03, "In the same place (\(String(format: "%.3f", simd_distance(center, field))) units away)")

    let clicked = makeIntroduction()
    run(clicked) { clicked.stage == .press }
    clicked.click()
    run(clicked, 0.4)
    check(clicked.stage == .opening, "A click does the same")

    let other = ShortcutDefinition(name: "Mine", action: .searchWeb, hotKey: ShortcutHotKey(keyCode: 40, modifiers: [.command, .shift], keyLabel: "K"))
    let again = makeIntroduction(shortcuts: [other])
    run(again) { again.stage == .press }
    check(again.hotKey == other.hotKey && again.desk.option.letter == "⌘⇧" && again.desk.space.letter == "K", "Who sees it again presses their own keys")
    _ = again.keyDown(key(40, "k", [.command, .shift]))
    check(again.stage == .opening, "Also with ⌘")
}

/// The modifiers are on both sides of the keyboard: only the one that is pressed goes down.
@MainActor
func checkSides(_ introduction: Introduction) {
    // What macOS says of each key, without sending it to anybody.
    func flags(_ code: CGKeyCode) -> UInt { UInt(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!.flags.rawValue) }
    func down() -> [String] {
        introduction.desk.keyboard.filter { $0.dip > 0.5 }.map { "\($0.letter) \($0.pose.place.x < 0 ? "left" : "right")" }
    }
    func hold(_ flags: UInt) -> [String] {
        introduction.hold(NSEvent.ModifierFlags(rawValue: flags))
        run(introduction, 0.3)
        return down()
    }
    for (sign, left, right) in [("⌘", CGKeyCode(55), CGKeyCode(54)), ("⌥", 58, 61), ("⌃", 59, 62), ("shift", 56, 60)] {
        check(hold(flags(left)) == ["\(sign) left"], "The left \(sign) moves only the left one (\(down()))")
        // A MacBook has only one Control, but a keyboard that is connected to it can have two.
        let isOne = sign == "⌃"
        check(hold(flags(left) | flags(right)) == (isOne ? ["\(sign) left"] : ["\(sign) left", "\(sign) right"]), "Both of them move both")
        check(hold(flags(right)) == [isOne ? "\(sign) left" : "\(sign) right"], "The right \(sign) moves only the right one, if there is one (\(down()))")
        check(hold(0).isEmpty, "And it comes up with it")
        check(hold(flags(left) & NSEvent.ModifierFlags.deviceIndependentFlagsMask.rawValue) == ["\(sign) left"], "A keyboard that does not say the side moves the left one")
        _ = hold(0)
    }
}

/// Every key of the Mac moves its own, and nothing else.
@MainActor
func checkEveryKey(_ introduction: Introduction) {
    let desk = introduction.desk
    var wrong: [String] = []
    for key in american.keys {
        guard let code = key.code else { continue }
        desk.hold(code, true)
        run(introduction, 0.15)
        let down = desk.keyboard.filter { $0.dip > 0.5 }
        let place = SIMD2((key.place.x - MacKeyboard.size.x / 2), key.place.y)
        if down.count != 1 || down[0].letter != key.name || (down[0].pose.place.x < 0) != (place.x < 0) && abs(place.x) > 0.1 { wrong.append(key.name) }
        desk.hold(code, false)
        run(introduction, 0.4)
    }
    check(wrong.isEmpty, "Each of the \(american.keys.count) keys moves its own (\(wrong))")
    introduction.capsLock()
    run(introduction, 0.1)
    check(desk.keyboard.filter { $0.dip > 0.5 }.map(\.letter) == ["caps lock"], "Also the one that macOS tells in another way")
    _ = introduction.keyDown(key(0, "a", .command))
    run(introduction, 0.1)
    check(desk.keyboard.contains { $0.letter == "A" && $0.dip > 0.5 }, "With ⌘ the other key goes down too")
    run(introduction, 0.6)
    check(desk.keyboard.allSatisfy { $0.dip < 0.1 }, "And it does not stay there")
    desk.hold(82, true)
    run(introduction, 0.1)
    check(desk.keyboard.allSatisfy { $0.dip < 0.1 }, "The keys that a MacBook does not have change nothing")
}

/// Where the keys are, and what is written on them, in some countries.
@MainActor
func checkKeyboards() {
    let names = [("US", false), ("Italian-Pro", true), ("Spanish-ISO", true), ("French", true), ("German", true), ("British", true), ("Dvorak", false)]
    for (name, isEuropean) in names {
        guard let keyboard = MacKeyboard(named: "com.apple.keylayout.\(name)", isEuropean: isEuropean) else { check(false, "\(name): there is no such keyboard"); continue }
        func area(_ key: MacKeyboard.Key) -> CGRect { CGRect(x: key.place.x - key.size.x / 2, y: key.place.y - key.size.y / 2, width: key.size.x, height: key.size.y).insetBy(dx: 0.01, dy: 0.01) }
        let whole = CGRect(x: 0, y: 0, width: MacKeyboard.size.x, height: MacKeyboard.size.y), keys = keyboard.keys, codes = keys.compactMap(\.code)
        var covered = keys.reduce(0) { $0 + $1.size.x * $1.size.y }
        // The part that the tall Return does not have, and the two empty places above the arrows.
        if isEuropean { covered -= MacKeyboard.notch }
        check(keys.allSatisfy { whole.contains(area($0)) } && abs(covered + 1 - whole.width * whole.height) < 0.001, "\(name): the rows are full, up to the same edge")
        let overlaps = keys.indices.flatMap { first in keys.indices.filter { $0 > first && area(keys[$0]).intersects(area(keys[first])) }.map { (keys[first], keys[$0]) } }
        // The one beside the lower part of the tall Return enters in its notch.
        check(overlaps.allSatisfy { $0.0.isTall || $0.1.isTall } && overlaps.count == (isEuropean ? 1 : 0), "\(name): no key is over another one")
        check(Set(codes).count == codes.count && codes.count == keys.count - 1, "\(name): each has its own number, but for Touch ID")
        let texts = ["cal", "15% di 80", "15% of 80", "timer 10 min tè", "timer 10 min tea", "timer 10 min té", "?"]
        check(texts.allSatisfy { $0.allSatisfy { keyboard.way(to: String($0)) != nil } }, "\(name): the examples can be written with it")
    }
    let italian = MacKeyboard(named: "com.apple.keylayout.Italian-Pro", isEuropean: true)!, french = MacKeyboard(named: "com.apple.keylayout.French", isEuropean: true)!
    check(italian.way(to: "è")! == (33, false) && italian.way(to: "?")! == (27, true) && french.way(to: "a")! == (12, false), "Each country has its letters where they are")
    check(italian.keys.first { $0.code == 41 }?.legend == .pair("ç", "ò") && american.keys.first { $0.code == 0 }?.legend == .letter("A"), "And what is written on them")
    check(!MacKeyboard.current().keys.isEmpty, "The one of this Mac can be read")
}

/// The user chooses another language for the keyboard in the menu bar, while the introduction is open.
@MainActor
func checkLanguage() {
    func keyboard(_ name: String, isEuropean: Bool = false) -> MacKeyboard { MacKeyboard(named: "com.apple.keylayout.\(name)", isEuropean: isEuropean)! }
    let french = keyboard("French"), dvorak = keyboard("Dvorak"), russian = keyboard("Russian")
    let introduction = makeIntroduction(), desk = introduction.desk
    /// The key that is physically there, as it is on the American keyboard.
    func cap(_ code: UInt16) -> KeyCap { desk.keyboard[american.keys.firstIndex { $0.code == code }!] }
    run(introduction) { introduction.stage == .press }
    introduction.change(to: french)
    check(cap(0).letter == "Q" && cap(12).letter == "A", "The keys on the desk have the letters of the new language")
    introduction.combine()
    var down: Set<UInt16> = []
    run(introduction, until: {
        if introduction.stage == .examples, introduction.search.query.count <= 3, introduction.now < 11 { for code in [0, 12] as [UInt16] where cap(code).dip > 0.4 { down.insert(code) } }
        return introduction.stage == .turn
    })
    check(down == [12], "The examples are written with the keys of that language (\(down))")

    // The keyboard comes back up after the long list.
    run(introduction, 1)
    let homes = desk.keyboard.map(\.pose.place)
    var highest = 0.0
    introduction.change(to: american)
    run(introduction, 0.03)
    let before = cap(0).letter
    for _ in 0..<72 { run(introduction, 1.0 / 60); highest = max(highest, cap(0).pose.place.z) }
    check(before == "Q" && cap(0).letter == "A" && highest > 0.5, "In the keyboard they turn over, and show it on the other side")
    check(zip(desk.keyboard, homes).allSatisfy { simd_distance($0.pose.place, $1) < 0.01 && $0.pose.turn.angle(to: simd_quatd(angle: 0, axis: [0, 0, 1])) < 0.01 }, "And they are back in their places")
    check(zip(desk.keyboard, american.keys).allSatisfy { $0.letter == $1.name }, "Each with the right letter")
    introduction.change(to: russian)
    introduction.change(to: french)
    run(introduction, 1.5)
    check(zip(desk.keyboard, french.keys).allSatisfy { $0.letter == $1.name }, "Also when it changes twice in a hurry")
    introduction.change(to: russian)
    run(introduction, 1.5)
    check(cap(0).letter == "Ф" && russian.way(to: "c")! == (8, false), "Who writes in other letters sees them, and the examples still work")
    introduction.change(to: keyboard("Italian-Pro", isEuropean: true))
    check(cap(0).letter == "Ф", "The shape of the keyboard is not a language")
    introduction.change(to: american)
    run(introduction, 1.5)

    introduction.goOn()
    introduction.set(ShortcutHotKey(keyCode: 40, modifiers: [.command, .shift], keyLabel: "K"), for: .terminalCommand)
    introduction.change(to: dvorak)
    run(introduction, 1.5)
    let browser = introduction.ready[1].hotKey, terminal = introduction.ready[2].hotKey
    check(browser.keyLabel == "B" && browser.keyCode == dvorak.way(to: "b")!.code && browser.keyCode != 11, "A shortcut that is offered keeps its letter, on the key where it is now")
    check(terminal.keyCode == 40 && terminal.keyLabel == "T", "One that the user has pressed keeps its key, with its new letter (\(terminal.keyLabel))")
    check(Set(desk.keyboard.filter { $0.color != nil }.map(\.letter)) == ["⌥", "", "⌘", "B", "shift", "T"], "And the lights follow them")
    introduction.goOn()
    introduction.change(to: french)
    run(introduction) { introduction.stage == .over }
    check(desk.keyboard.allSatisfy { $0.shownSize < 0.01 }, "In flight it does not change anything")

    let calm = makeIntroduction(isCalm: true)
    run(calm) { calm.stage == .press }
    calm.combine()
    run(calm) { calm.stage == .examples }
    calm.change(to: french)
    run(calm, 0.05)
    check(zip(calm.desk.keyboard, french.keys).allSatisfy { $0.letter == $1.name && $0.pose.place.z < 0.3 }, "Without movement the letters just change")
}

@MainActor
func checkExamples() {
    let introduction = makeIntroduction()
    run(introduction) { introduction.stage == .press }
    introduction.combine()
    var texts: [String] = [], titles: Set<String> = [], seen: [String: [SearchResult]] = [:], lowest = 0.0
    run(introduction, until: {
        let query = introduction.search.query
        if introduction.stage == .examples {
            titles.insert(introduction.title)
            if texts.last != query { texts.append(query) }
            seen[query] = introduction.search.results
            lowest = max(lowest, introduction.desk.room)
        }
        return introduction.stage == .turn
    })
    func results(_ query: String) -> [SearchResult] { seen[query] ?? [] }
    check(texts.starts(with: ["", "c", "ca", "cal", "ca", "c", ""]), "It writes one letter at a time, and deletes them")
    check(results("cal").compactMap { if case .application(let app) = $0 { app.name } else { nil } } == ["Calculator", "Calendar"], "It finds the apps that every Mac has")
    check(results(tr("15% di 80")).contains { if case .calculation(let result) = $0 { result.formatted() == "12" } else { false } }, "It calculates")
    check(results(tr("timer 10 min tè")).contains { if case .startTimer(600, let name) = $0 { !name.isEmpty } else { false } }, "It offers a timer")
    check(results("?").count == 10, "It lists what it can do")
    check(titles.count == 4, "Each example has its own words")
    check(lowest > 3, "The keyboard makes room for a long list")
    check(introduction.now < 26, "The examples end after \(String(format: "%.0f", introduction.now)) seconds")
    check(introduction.search.query.isEmpty && introduction.stage == .turn, "Then it is the turn of the user")

    check(!introduction.keyDown(key(1, "s")), "What they write goes in the capsule")
    run(introduction, 0.1)
    let written = introduction.desk.keyboard.first { $0.letter == "S" }!
    check(written.dip > 0.7, "And the same key goes down on the desk")
    introduction.keyUp(key(1, "s", isUp: true))
    run(introduction, 0.4)
    check(written.dip < 0.1, "Until it is let go")
    checkSides(introduction)
    checkEveryKey(introduction)
    _ = introduction.keyDown(key(2, "d"))
    introduction.search.query = "s"
    check(introduction.keyDown(key(53, "\u{1b}")) && introduction.search.query.isEmpty && introduction.stage == .turn, "Esc deletes what is written")
    check(introduction.keyDown(key(49, "\u{a0}", .option)) && introduction.stage == .choice, "The combination closes the capsule, as it always will")
    run(introduction, 0.4)
    check(introduction.desk.keyboard.allSatisfy { $0.dip < 0.1 }, "And a key that was still down comes up")

    let hasty = makeIntroduction()
    var hasFocus = false
    hasty.onTurn = { hasFocus = true }
    run(hasty) { hasty.stage == .press }
    hasty.combine()
    check(hasty.keyDown(key(36, "\r")) && hasty.stage == .opening, "Nothing stops the keys in the air")
    run(hasty) { hasty.search.query == "ca" }
    check(!hasty.keyDown(key(1, "s")) && hasty.stage == .turn && hasty.search.query.isEmpty && hasFocus, "Who starts writing takes the place of the examples")
    run(hasty, 5)
    check(hasty.stage == .turn && hasty.search.query.isEmpty, "Which do not go on by themselves")
    check(hasty.keyDown(key(36, "\r")) && hasty.stage == .choice, "Return goes on")
}

@MainActor
func checkChoice() {
    func arrive(_ shortcuts: [ShortcutDefinition] = []) -> Introduction {
        let introduction = makeIntroduction(shortcuts: shortcuts)
        run(introduction) { introduction.stage == .press }
        introduction.combine()
        run(introduction) { introduction.stage == .examples }
        introduction.goOn(); introduction.goOn()
        run(introduction, 0.5)
        return introduction
    }
    func colors(_ introduction: Introduction) -> Set<String> { Set(introduction.desk.keyboard.filter { $0.color != nil }.map(\.letter)) }

    let introduction = arrive()
    var end: Introduction.End?
    introduction.onEnd = { end = $0 }
    check(introduction.stage == .choice && !introduction.isCapsuleShown, "The choice takes the place of the capsule")
    check(introduction.ready.map(\.choice) == [.webSearch, .browser, .terminalCommand, .convertFile], "It offers four shortcuts")
    check(introduction.ready.filter(\.isOn).map(\.choice) == [.webSearch, .browser], "Two of them are on")
    check(colors(introduction) == ["⌥", "", "⌘", "B"], "Their keys are lit on the desk")
    let lit = introduction.desk.keyboard.filter { $0.color != nil }
    check(lit.count == 4 && lit.allSatisfy { $0.pose.place.x < 0.5 }, "Each one once: ⌘ and ⌥ on both sides would seem pressed together (\(lit.map(\.letter)))")
    introduction.toggle(.browser); introduction.toggle(.terminalCommand)
    check(colors(introduction) == ["⌥", "", "⌘", "T"], "And follow the choice")
    introduction.toggle(.terminalCommand)
    introduction.set(ShortcutHotKey(keyCode: 40, modifiers: [.command, .shift], keyLabel: "K"), for: .browser)
    check(introduction.ready[1].hotKey.displayText == "⌘ ⇧ K" && introduction.ready[1].isOn && colors(introduction).contains("K"), "The keys can be changed, which turns it on")
    introduction.set(introduction.ready[0].hotKey, for: .browser)
    check(introduction.ready[1].hotKey.keyLabel == "K" && introduction.problem != nil, "Not with those of another one")
    introduction.toggle(.convertFile); introduction.toggle(.convertFile)
    introduction.set(QuickSearchPreference.defaultHotKey, for: .webSearch)
    check(introduction.ready[0].hotKey.modifiers == .option && introduction.problem?.contains(tr("Ricerca rapida")) == true, "Nor with those of the quick search")
    introduction.icon = CGPoint(x: 1200, y: 16)
    introduction.goOn()
    check(introduction.stage == .leaving && end == nil, "Return creates them, and everything leaves")
    run(introduction) { introduction.stage == .over }
    check(end?.shortcuts.map(\.choice) == [.webSearch, .browser] && end?.shortcuts.last?.hotKey.keyLabel == "K", "It hands over what was chosen")
    let place = introduction.layout.place(of: CGPoint(x: 1200, y: 16))
    let farthest = introduction.desk.keyboard.map { simd_distance(introduction.desk.seen($0.pose.place), place) }.max() ?? 9
    check(farthest < 0.2, "Every key ends in the icon of the menu bar")

    let mine = [
        ShortcutDefinition(name: "Mine", action: .searchWeb, hotKey: ShortcutHotKey(keyCode: 49, modifiers: .control, keyLabel: " ")),
        ShortcutDefinition(name: "Site", action: .openWebsite(url: "https://example.com"), hotKey: ShortcutHotKey(keyCode: 11, modifiers: [.command, .option], keyLabel: "B"))
    ]
    let again = arrive(mine)
    var other: Introduction.End?
    again.onEnd = { other = $0 }
    check(again.ready[0].isMine && again.ready[0].hotKey == mine[0].hotKey, "Who already has one sees it with their keys")
    check(!again.ready[1].isMine && !again.ready[1].isOn && again.ready[1].hotKey != mine[1].hotKey, "Keys already in use are not offered, and nothing is on by itself")
    again.toggle(.webSearch)
    check(again.ready[0].isOn, "It cannot be taken away from here")
    again.set(mine[1].hotKey, for: .browser)
    check(again.problem?.contains("Site") == true, "It says what has those keys")
    again.goOn()
    run(again) { again.stage == .over }
    check(other?.shortcuts.isEmpty == true, "Nothing is created twice")
}

@MainActor
func checkLeaving() {
    for stage in [Introduction.Stage.arrival, .press, .opening, .examples, .choice] {
        let introduction = makeIntroduction()
        var ends: [Introduction.End] = []
        introduction.onEnd = { ends.append($0) }
        if stage == .choice {
            run(introduction) { introduction.stage == .press }
            introduction.combine()
            run(introduction) { introduction.stage == .examples }
            introduction.goOn(); introduction.goOn()
        } else {
            run(introduction, until: {
                if introduction.stage == .press, stage != .press { introduction.combine() }
                return introduction.stage == stage
            })
        }
        check(introduction.stage == stage && introduction.keyDown(key(53, "\u{1b}")) && introduction.stage == .over, "Esc ends it during \(stage)")
        run(introduction, 3)
        introduction.skip()
        check(ends.count == 1 && ends[0].shortcuts.isEmpty && ends[0].isSkipped, "Once, without creating anything")
    }
}

/// Nothing may cover something else, on any screen.
@MainActor
func checkPlaces() {
    for size in [(1024, 640), (1024, 768), (1280, 800), (1512, 982), (1920, 1080), (3440, 1440), (1080, 1920), (5120, 1440)].map({ CGSize(width: $0.0, height: $0.1) }) {
        let name = "\(Int(size.width))×\(Int(size.height))", introduction = makeIntroduction(size), layout = introduction.layout, desk = introduction.desk
        run(introduction) { introduction.stage == .press }
        run(introduction, 1.2)
        let whole = CGRect(origin: .zero, size: size)
        func area(_ key: KeyCap) -> CGRect {
            // As much as it needs, turned as it is.
            let across = key.pose.turn.act([key.half.x, 0, 0]), up = key.pose.turn.act([0, key.half.y, 0]), half = SIMD2(abs(across.x) + abs(up.x), abs(across.y) + abs(up.y))
            let center = desk.seen(key.pose.place), corner = layout.point(center.x - half.x, center.y + half.y)
            return CGRect(x: corner.x, y: corner.y, width: 2 * half.x * layout.unit, height: 2 * half.y * layout.unit)
        }
        let large = [area(desk.option), area(desk.space)]
        check(large.allSatisfy(whole.contains) && !large[0].intersects(large[1]), "\(name): the two large keys are in sight")
        let busy = large + [layout.words, layout.corner]
        let covered = desk.keyboard.filter { key in busy.contains { $0.insetBy(dx: 1, dy: 1).intersects(area(key)) } }
        check(covered.isEmpty, "\(name): the small ones leave room for them and for the words (\(covered.map(\.letter)))")
        let round = desk.keyboard.filter { !$0.isLong && whole.intersects(area($0)) }
        var closest = 9.0
        for (index, key) in round.enumerated() {
            for other in round.dropFirst(index + 1) { closest = min(closest, simd_distance(key.pose.place, other.pose.place)) }
        }
        check(closest > 2 * 2.0.squareRoot() * KeyDesk.key.x && round.count > 25, "\(name): they do not lie on each other (\(round.count) in sight)")
        check(layout.field.minY > layout.words.maxY && layout.words.minY > 38, "\(name): the words are between the menu bar and the capsule")
        let longest = layout.field.minY + layout.scale(WebSearchModel.largestSize.height)
        check(longest < size.height, "\(name): the longest list fits")
        let tiles = layout.tiles
        check(tiles.count == 6 && tiles.allSatisfy { whole.contains($0) && $0.minY > layout.words.maxY }, "\(name): so do the choices")
        check(tiles.indices.allSatisfy { index in tiles.dropFirst(index + 1).allSatisfy { !$0.intersects(tiles[index]) } }, "\(name): one beside the other")
        introduction.combine()
        run(introduction) { introduction.stage == .examples }
        introduction.goOn(); introduction.goOn()
        run(introduction, 0.8)
        let top = desk.keyboard.map { area($0).minY }.min() ?? 0
        check(top > (tiles.map(\.maxY).max() ?? 0), "\(name): the keyboard is below them")
        check(desk.keyboard.allSatisfy { whole.contains(area($0)) }, "\(name): and all of it is in sight")
        introduction.skip()
    }
}

@MainActor
func checkCalm() {
    let introduction = makeIntroduction(isCalm: true)
    var highest = 0.0, turned = 0.0
    let watch = {
        for key in introduction.desk.keyboard where key.fades > 0.01 && key.shownSize > 0.01 {
            highest = max(highest, key.pose.place.z)
            turned = max(turned, simd_quatd(angle: 0, axis: [0, 0, 1]).angle(to: key.pose.turn))
        }
    }
    run(introduction, 1, each: watch)
    check(introduction.stage == .press, "Without movement it asks for the keys at once")
    introduction.combine()
    run(introduction, 5, each: watch)
    introduction.goOn(); introduction.goOn()
    run(introduction, 1, each: watch)
    introduction.goOn()
    run(introduction, 3, each: watch)
    check(introduction.stage == .over && highest < 0.3 && turned < 1, "Nothing falls, jumps, or turns (\(String(format: "%.2f", highest)))")
}

// MARK: Music

/// The checks run from the folder of the project.
let musicFile = URL(fileURLWithPath: "Assets/introduction.m4a")

func loudness(_ samples: ArraySlice<Float>) -> Double {
    samples.isEmpty ? 0 : (samples.reduce(0) { $0 + Double($1 * $1) } / Double(samples.count)).squareRoot()
}

extension MusicMixer {
    /// What would be heard for some time, on the left.
    func listen(_ seconds: Double, at time: Double) -> [Float] {
        var left: [Float] = [], other = [Float](repeating: 0, count: 480)
        for block in 0..<Int((seconds * 100).rounded()) {
            var part = [Float](repeating: 9, count: 480)
            render(480, at: time + Double(block) / 100, left: &part, right: &other)
            left += part
        }
        return left
    }
}

@MainActor
func checkMixer() throws {
    let mixer = MusicMixer()
    check(mixer.listen(0.1, at: 0).allSatisfy { $0 == 0 }, "Without the file there is only silence")
    mixer.play(.song, at: 0)
    check(mixer.listen(0.1, at: 0).allSatisfy { $0 == 0 }, "Also when something should be playing")
    try mixer.load(musicFile)

    // The file.
    var last = 0.0
    for piece in MusicPiece.allCases {
        check(piece.place.lowerBound >= last && piece.place.upperBound <= mixer.length, "\(piece) has its place in the file")
        last = piece.place.upperBound
        let pause = mixer.samples(from: piece.place.upperBound + 0.02, for: 0.05)
        check(loudness(pause[...]) < 0.0005, "After \(piece) there is a pause")
        let sound = mixer.samples(from: piece.place.lowerBound, for: piece.place.upperBound - piece.place.lowerBound)
        let peak = sound.map(abs).max() ?? 0
        check(peak > 0.05 && peak < 0.8, "\(piece) is neither silent nor too loud (\(peak))")
        if let part = piece.repeated {
            let start = mixer.samples(from: part.lowerBound, for: 0.05), end = mixer.samples(from: part.upperBound, for: 0.05)
            let difference = loudness(zip(start, end).map { $0 - $1 }[...])
            check(difference < loudness(start[...]) * 0.12, "\(piece) goes back to its start without a jump (\(difference / loudness(start[...])))")
            check(((part.upperBound - part.lowerBound) / Introduction.beat).truncatingRemainder(dividingBy: 16) == 0, "After whole bars")
        } else {
            check(loudness(sound.suffix(480)) < 0.002, "\(piece) ends in silence")
        }
    }
    let song = MusicPiece.song.place.lowerBound + 2 * Introduction.beat
    let before = loudness(mixer.samples(from: song - 0.03, for: 0.03)[...]), after = loudness(mixer.samples(from: song, for: 0.03)[...])
    check(after > before * 1.5, "The song opens two beats after the keys (\(after / before) times louder)")
    check(loudness(mixer.samples(from: song, for: 10)[...]) > 1.4 * loudness(mixer.samples(from: 0, for: 10)[...]), "And is louder than what comes before them")

    // The voices.
    _ = mixer.listen(0.1, at: 1)
    mixer.stop()
    check(mixer.playing.isEmpty && mixer.listen(0.1, at: 2).allSatisfy { $0 == 0 }, "It can be stopped")
    mixer.play(.waiting, at: 10)
    let whole = mixer.listen(45, at: 10), steps = zip(whole, whole.dropFirst()).map { abs($0 - $1) }
    check(loudness(whole.suffix(48_000)) > 0.01, "What is repeated never ends")
    let seam = Int(20 * MusicMixer.rate)
    check((steps[(seam - 200)..<(seam + 200)].max() ?? 1) < 1.5 * (steps[0..<seam].max() ?? 0), "And makes no click where it starts again")
    mixer.fade(.waiting, to: 0, over: 0.5)
    let fading = mixer.listen(1, at: 55)
    check(loudness(fading[0..<2_400]) > 0.005 && fading.suffix(20_000).allSatisfy { $0 == 0 } && mixer.playing.isEmpty, "It fades, and then it is over")

    mixer.play(.song, at: 100)
    _ = mixer.listen(1, at: 100)
    check(abs((mixer.position(of: .song) ?? 0) - 1) < 0.001, "It knows where it is")
    _ = mixer.listen(1, at: 150)
    check(abs((mixer.position(of: .song) ?? 0) - 2) < 0.001, "While the speakers sleep it waits")
    mixer.put(.song, to: 2.03, at: 151)
    _ = mixer.listen(1, at: 151)
    check(abs((mixer.position(of: .song) ?? 0) - 3) < 0.001, "It does not jump for a little")
    mixer.put(.song, to: 60, at: 160)
    _ = mixer.listen(1, at: 160.5)
    check(abs((mixer.position(of: .song) ?? 0) - 21.5) < 0.001, "It can be put in another place, also after the end (\(mixer.position(of: .song) ?? 0))")
    mixer.stop()
    mixer.play(.song, at: 200)
    _ = mixer.listen(4, at: 200)
    let onTime = mixer.listen(0.1, at: 204)
    mixer.stop()
    mixer.play(.song, at: 300)
    let late = mixer.listen(0.1, at: 304)
    check(zip(late, onTime).allSatisfy { abs($0 - $1) < 0.0001 }, "When the speakers wake up late it is where it would have been")
    mixer.stop()
    mixer.play(.tap, at: 400)
    check(mixer.listen(0.1, at: 402).allSatisfy { $0 == 0 } && mixer.playing.isEmpty, "But what is already over is not heard")

    for _ in 0..<200 { mixer.play(.thump, at: 500) }
    let crowd = mixer.listen(0.5, at: 500)
    check((crowd.map(abs).max() ?? 2) <= 1 && crowd.allSatisfy(\.isFinite), "Many sounds together are not too much (\(crowd.map(abs).max() ?? 0))")
    mixer.stop()
    var left = [Float](repeating: 0, count: 4_800), right = left
    mixer.play(.tap, at: 600, side: 1)
    mixer.render(4_800, at: 600, left: &left, right: &right)
    check(loudness(right[...]) > 4 * loudness(left[...]), "A sound comes from its side")
}

/// The introduction with its music, without a speaker.
@MainActor
final class Concert {
    let introduction: Introduction
    let music: IntroductionMusic
    private(set) var time = 50.0
    /// How loud each picture was.
    private(set) var levels: [Double] = []
    private(set) var sounds: [(time: Double, sound: KeyDesk.Sound)] = []
    private(set) var pressed = 0.0

    init(_ introduction: Introduction) throws {
        self.introduction = introduction
        music = IntroductionMusic(hasSpeaker: false)
        try music.mixer.load(musicFile)
        music.clock = { [unowned self] in time }
        music.follow(introduction)
        introduction.onOpening = { [unowned self] in pressed = introduction.now }
        let play = introduction.desk.onSound
        introduction.desk.onSound = { [unowned self] in
            sounds.append((introduction.now, $0))
            play($0)
        }
        music.start()
        introduction.begin()
    }

    func run(_ seconds: Double) {
        for _ in 0..<Int((seconds * 60).rounded()) { step() }
    }

    func run(until isDone: () -> Bool) {
        for _ in 0..<3600 where !isDone() { step() }
    }

    private func step() {
        introduction.step(by: 1.0 / 60)
        listen()
    }

    private func listen() {
        var left = [Float](repeating: 0, count: 800), right = left
        music.mixer.render(800, at: time, left: &left, right: &right)
        levels.append(loudness(left[...]) + loudness(right[...]))
        time += 1.0 / 60
    }

    /// The pictures stop, and after a moment the speakers too: only the clock goes on.
    func pause(_ seconds: Double) {
        music.isWatched = false
        for _ in 0..<60 { listen() }
        time += seconds
        music.isWatched = true
    }

    func level(_ seconds: Double) -> Double {
        let part = levels.suffix(Int(seconds * 60))
        return part.reduce(0, +) / Double(max(1, part.count))
    }

    var touches: [(time: Double, isLarge: Bool)] {
        sounds.compactMap { if case .touch(_, _, let isLarge) = $0.sound { ($0.time, isLarge) } else { nil } }
    }

    var notes: [(time: Double, note: Int)] {
        sounds.compactMap { if case .note(let note, _, _) = $0.sound { ($0.time, note) } else { nil } }
    }
}

@MainActor
func checkMusic() throws {
    let introduction = makeSilent(), concert = try Concert(introduction), desk = introduction.desk
    concert.run(0.6)
    check(concert.level(0.1) > 0 && concert.level(0.1) < 0.03, "The music starts softly")
    var landed: [Double] = [], wasInTheAir = true
    concert.run(until: {
        let isInTheAir = desk.space.pose.place.z > desk.space.depth / 2 + 0.12
        if wasInTheAir, !isInTheAir { landed.append(introduction.now) }
        wasInTheAir = isInTheAir
        return introduction.now > 2.2
    })
    let large = concert.touches.filter(\.isLarge)
    check(large.count >= 2 && landed.contains { abs($0 - (large.last { $0.time < landed[0] + 0.05 }?.time ?? 9)) < 0.04 }, "The large keys are heard when they touch the desk (\(landed.first ?? 0))")
    check(concert.touches.count > desk.keyboard.count, "And the small ones too (\(concert.touches.count) touches)")
    concert.run(until: { introduction.stage == .press })
    concert.run(3)
    let waiting = concert.level(2)
    check(waiting > 0.005 && concert.music.mixer.playing == [.waiting], "It waits for the keys")

    let quiet = concert.sounds.count
    introduction.hold(.option); introduction.hold(.option)
    check(concert.sounds.count == quiet + 1, "The first of the two makes its sound, once")
    introduction.hold([])
    introduction.combine()
    let pressed = introduction.now
    check(concert.music.mixer.playing.contains(.song), "The song starts with the two keys")
    concert.run(0.1)
    check(concert.level(0.1) > 2 * waiting, "Which are heard at once")
    concert.run(until: { introduction.isCapsuleShown })
    check(abs(introduction.now - pressed - 2 * Introduction.beat) < 0.02, "The capsule opens on the beat")
    check(concert.music.mixer.playing.filter { $0 == .waiting || $0 == .song } == [.song], "What was before is over")
    let beforeLanding = concert.touches.count
    concert.run(until: { introduction.stage == .examples })
    check(concert.touches.count - beforeLanding == desk.keyboard.count, "Every key is heard when it finds its place in the keyboard")

    // Each example starts with a beat, and is written on the music.
    var starts: [Double] = [], letters: [Double] = [], title = "", written = ""
    concert.run(until: {
        let now = introduction.now - pressed, query = introduction.search.query
        if introduction.title != title { starts.append(now); title = introduction.title }
        if query.count > written.count { letters.append(now) }
        written = query
        return introduction.stage == .turn
    })
    func distance(_ time: Double, _ step: Double) -> Double { let part = (time / step).truncatingRemainder(dividingBy: 1); return part * step }
    check(starts.count == 5 && starts.allSatisfy { distance($0 + 0.001, Introduction.beat) < 0.02 }, "Each example, and the turn of the user, starts with a beat (\(starts.map { String(format: "%.2f", $0) }))")
    check(letters.count > 20 && letters.allSatisfy { distance($0 + 0.001, Introduction.beat / 8) < 0.02 }, "The letters are written on the music")
    check(concert.notes.count == letters.count, "And each one is a note")
    concert.run(3)
    check(concert.level(2) > 0.01, "The music goes on during the turn of the user")

    let before = concert.notes.count
    _ = introduction.keyDown(key(0, "a")); _ = introduction.keyDown(key(37, "l")); _ = introduction.keyDown(key(12, "q"))
    let played = concert.notes.suffix(3).map(\.note)
    check(concert.notes.count == before + 3 && played[1] > played[0] && played[2] > played[0], "The keyboard can be played: higher to the right and above")
    let scale: Set<Int> = [2, 4, 6, 9, 11]
    check((-5...16).allSatisfy { scale.contains(Int(IntroductionMusic.pitch($0)) % 12) }, "Every key is a note of the song")
    check((-5...16).allSatisfy { IntroductionMusic.pitch($0) < IntroductionMusic.pitch($0 + 1) }, "From low to high")
    introduction.goOn()
    concert.run(0.5)
    let beforeChoice = concert.notes.count
    introduction.toggle(.terminalCommand)
    check(concert.notes.count - beforeChoice == 3, "A shortcut that is chosen is a chord of its keys")

    let beforeLeaving = concert.notes.count
    introduction.goOn()
    concert.run(until: { introduction.stage == .over })
    let run = concert.notes.dropFirst(beforeLeaving).map(\.note)
    check(run.count > 10 && zip(run, run.dropFirst()).allSatisfy { $0 < $1 }, "The keys that enter the icon go up the scale")
    check(concert.music.mixer.playing.contains(.arrival) && !concert.music.mixer.playing.contains(.song), "At the end only the last chord is left")
    concert.run(1)
    check(concert.level(0.5) > 0.005, "It is heard after the introduction is over")
    concert.run(6)
    check(concert.level(0.1) == 0 && concert.music.mixer.playing.isEmpty, "And then silence")
}

@MainActor
func makeSilent(isCalm: Bool = false) -> Introduction {
    Introduction(
        layout: IntroductionLayout(size: screen), shortcuts: [], applications: applications,
        options: SearchOptions.value(from: UserDefaults(suiteName: "IntroductionChecks")!),
        quickSearch: QuickSearchPreference.defaultHotKey, startsAtLogin: false, isCalm: isCalm, keyboard: american
    )
}

@MainActor
func checkSilence() throws {
    let introduction = makeSilent(), concert = try Concert(introduction)
    concert.run(until: { introduction.stage == .press })
    concert.run(2)
    introduction.hasMusic = false
    concert.run(1)
    check(concert.level(0.3) == 0, "The music can be turned off")
    introduction.combine()
    concert.run(4)
    check(concert.level(3) == 0, "And stays off with what happens after")
    introduction.hasMusic = true
    concert.run(1)
    check(concert.level(0.3) > 0.01, "It comes back")
    let other = makeSilent(), straight = try Concert(other)
    straight.run(until: { other.stage == .press })
    straight.run(3)
    other.combine()
    straight.run(5)
    check(abs(straight.level(0.1) - concert.level(0.1)) < 0.004, "At the same point of the song")

    concert.music.isInFront = false
    concert.run(1)
    check(concert.level(0.3) == 0, "It is silent while another app is in front")
    concert.music.isInFront = true
    concert.run(1)
    concert.music.isWatched = false
    concert.run(1)
    check(concert.level(0.3) == 0, "And when nobody is looking")
    concert.music.isWatched = true
    concert.run(1)
    check(concert.level(0.3) > 0.01, "It starts again with them")
    let pressed = concert.pressed
    for pause in [0, 7.3, 200] {
        concert.pause(pause)
        concert.run(1)
        let place = concert.music.mixer.position(of: .song) ?? 0
        check(concert.level(0.3) > 0.01 && abs(place - (introduction.now - pressed)) < 0.04, "After a pause of \(pause) seconds music and pictures are still together (\(place), \(introduction.now - pressed))")
    }
    introduction.skip()
    concert.run(0.8)
    check(concert.level(0.1) == 0, "Esc takes the music away too")

    weak var gone: IntroductionMusic?
    autoreleasepool {
        let short = makeSilent(), music = IntroductionMusic(file: nil, hasSpeaker: false)
        gone = music
        music.follow(short)
        music.start()
        short.hasMusic = false
        short.skip()
        music.close()
    }
    for _ in 0..<20 where gone != nil { settle(0.1) }
    check(gone == nil, "Closed without music, nothing stays awake")

    let calm = makeSilent(isCalm: true), soft = try Concert(calm)
    soft.run(until: { calm.stage == .press })
    calm.combine()
    soft.run(until: { calm.stage == .examples })
    check(soft.touches.isEmpty && soft.level(1) > 0.01, "Without movement there is the music, but not the keys that fall")
    calm.goOn(); calm.goOn(); calm.goOn()
    soft.run(until: { calm.stage == .over })
    soft.run(1)
    check(soft.level(0.5) > 0.005, "And the last chord")
}

@MainActor
func settle(_ seconds: TimeInterval = 0.05) {
    RunLoop.main.run(until: Date() + seconds)
}

/// The introduction in the app, with a folder of its own.
@MainActor
func checkApp(in folder: URL) throws {
    try? FileManager.default.removeItem(at: folder)
    func saved() -> [ShortcutDefinition] { (try? ShortcutStore(fileURL: folder.appendingPathComponent("shortcuts.json")))?.shortcuts ?? [] }
    let model = ShortcutAppModel(support: folder)
    check(!model.hasBeenUsed, "Without saved shortcuts and checks for updates, the app is new")
    let introduction = model.beginIntroduction(on: screen)
    introduction.begin()
    run(introduction) { introduction.stage == .press }
    model.hotKeys.onQuickSearch?(); settle()
    check(introduction.stage == .opening, "The combination opens the search also when macOS gives it to the app and not to the window")
    var chosen = Array(introduction.ready.prefix(2))
    chosen[1].hotKey = ShortcutHotKey(keyCode: 105, modifiers: [.command, .option, .control], keyLabel: "")
    chosen[0].hotKey = ShortcutHotKey(keyCode: 107, modifiers: [.command, .option, .control], keyLabel: "")
    model.endIntroduction(Introduction.End(shortcuts: chosen, startsAtLogin: model.launchesAtLogin))
    check(model.shortcuts.map(\.action) == [.searchWeb, .openDefaultBrowser] && saved() == model.shortcuts, "The shortcuts chosen are in the app and on the disk")
    check(model.shortcuts.map(\.name) == [ShortcutActionChoice.webSearch.title, ShortcutActionChoice.browser.title], "With their names")
    check(model.introduction == nil && model.errorMessage == nil && model.quickSearchIsActive, "And the keys of the app work again")
    check(ShortcutAppModel(support: folder).hasBeenUsed, "Now the app is not new anymore")

    let again = model.beginIntroduction(on: screen)
    check(again.ready.filter(\.isMine).map(\.choice) == [.webSearch, .browser], "Seen again, it knows them")
    model.endIntroduction(Introduction.End(startsAtLogin: !model.launchesAtLogin, isSkipped: true))
    check(model.shortcuts.count == 2 && model.introduction == nil && model.settingsError == nil, "Skipping it changes nothing")
    weak var gone: Introduction?
    autoreleasepool {
        let once = model.beginIntroduction(on: screen)
        gone = once
        once.begin()
        run(once) { once.stage == .examples }
        once.skip()
        model.endIntroduction(Introduction.End(startsAtLogin: model.launchesAtLogin, isSkipped: true))
    }
    settle()
    check(gone == nil, "Nothing of it stays in memory")
    try? FileManager.default.removeItem(at: folder)
}

/// The window, for real: it covers the screen for some seconds.
@MainActor
func checkWindow(in folder: URL) throws {
    try? FileManager.default.removeItem(at: folder)
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.finishLaunching()
    let model = ShortcutAppModel(support: folder), coordinator = IntroductionCoordinator()
    // With the speakers of the Mac, but at zero.
    weak var music: IntroductionMusic?
    coordinator.makeMusic = {
        let new = IntroductionMusic(file: musicFile, loudness: 0)
        music = new
        return new
    }
    coordinator.player = NowPlayingCenter.Player(
        read: { #"{"app":"com.example.radio","name":"Radio","title":"Song","playing":true}"#.data(using: .utf8) }, send: { _ in }, seek: { _ in }
    )
    let screen = NSScreen.main!
    let introduction = model.beginIntroduction(on: screen.frame.size)
    var end: Introduction.End?
    introduction.onEnd = { end = $0; coordinator.close() }
    func wait(_ seconds: Double = 12, until isDone: () -> Bool) {
        let limit = Date() + seconds
        while !isDone(), Date() < limit {
            while let event = NSApp.nextEvent(matching: .any, until: Date() + 0.01, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }
    func press(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: coordinator.window?.windowNumber ?? 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            )!, atStart: false)
        }
    }
    coordinator.show(introduction, on: screen)
    let window = coordinator.window!
    wait(1) { window.isKeyWindow }
    check(window.isVisible && window.isKeyWindow && window.frame == screen.frame, "It covers the screen and has the keyboard")
    check(window.level < .mainMenu && window.level.rawValue > Int(CGWindowLevelForKey(.dockWindow)), "Above the Dock, below the menu bar")
    var frames = 0, first: Double?, last = 0.0
    coordinator.onFrame = { time in
        first = first ?? time
        last = time
        frames += 1
    }
    let start = Date()
    wait { first != nil }
    check(Date().timeIntervalSince(start) < 1, "It starts after \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    wait { introduction.stage == .press }
    check(!introduction.hasMusic, "Who is already listening to something is not disturbed")
    introduction.hasMusic = true
    let speed = Double(frames - 1) / (last - (first ?? 0))
    check(introduction.stage == .press && speed > 50, "The keys fall at \(Int(speed)) frames each second")
    introduction.combine()
    wait { introduction.search.query == "ca" }
    press(15, "r")
    wait(1) { introduction.stage == .turn && introduction.search.query == "r" }
    press(0, "a"); press(1, "s")
    wait(1) { introduction.search.query == "ras" }
    check(introduction.stage == .turn && introduction.search.query == "ras", "Who starts writing finds every letter in the capsule (\(introduction.search.query))")
    press(36, "\r")
    wait(1) { introduction.stage == .choice }
    check(introduction.stage == .choice, "Return goes on to the choice")
    introduction.toggle(.browser); introduction.toggle(.webSearch)
    wait(0.5) { false }
    // How long the picture stands still when everything starts to fly.
    var still = 0.0, before = last
    coordinator.onFrame = { time in
        if introduction.stage == .leaving { still = max(still, time - before) }
        before = time
    }
    press(36, "\r")
    wait { end != nil }
    check(end?.isSkipped == false && end?.shortcuts.isEmpty == true, "And again to the end")
    check(still < 0.1, "Which starts at once (\(Int(still * 1000)) ms)")
    // Asked again before it has disappeared.
    let hurried = model.beginIntroduction(on: screen.frame.size)
    hurried.onEnd = { end = $0; coordinator.close() }
    coordinator.show(hurried, on: screen)
    let second = coordinator.window
    wait(2) { !window.isVisible && hurried.now > 0.3 }
    check(!window.isVisible && second?.isVisible == true && second?.isKeyWindow == true && hurried.now > 0.3, "The window leaves the screen, and it can be seen again at once")
    press(53, "\u{1b}")
    wait(2) { second?.isVisible == false }
    check(end?.isSkipped == true && !coordinator.isOpen && second?.isVisible == false, "Esc takes it away at once")
    wait(8) { music == nil }
    check(music == nil, "And then the speakers can sleep")
    try? FileManager.default.removeItem(at: folder)
}

private extension simd_quatd {
    func angle(to other: simd_quatd) -> Double { 2 * acos(min(1, abs(simd_dot(self, other)))) }
}

@main
@MainActor
enum IntroductionChecks {
    static func main() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IntroductionChecks", isDirectory: true)
        do {
            if CommandLine.arguments.contains("--windows") { try checkWindow(in: folder) } else { try checkApp(in: folder) }
        } catch { check(false, "\(error)") }
        guard !CommandLine.arguments.contains("--windows") else { exit(failures == 0 ? 0 : 1) }
        checkWhoSeesIt()
        checkKeys()
        checkKeyboards()
        checkLanguage()
        checkExamples()
        checkChoice()
        checkLeaving()
        checkPlaces()
        checkCalm()
        do {
            try checkMixer()
            try checkMusic()
            try checkSilence()
        } catch { check(false, "\(error)") }
        print(failures == 0 ? "All introduction checks passed" : "\(failures) checks failed")
        exit(failures == 0 ? 0 : 1)
    }
}
