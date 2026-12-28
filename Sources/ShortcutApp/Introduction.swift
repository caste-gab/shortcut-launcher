import AppKit
import ShortcutCore
import simd
import SwiftUI

/// When the introduction opens by itself: after the first installation, until it is finished or skipped.
enum IntroductionPreference {
    static let key = "introduction"
    private static let waiting = "waiting"
    private static let done = "done"

    /// `hasBeenUsed` tells who comes from a version without introduction, and does not need it.
    static func isNeeded(in defaults: UserDefaults, hasBeenUsed: Bool) -> Bool {
        if let state = defaults.string(forKey: key) { return state == waiting }
        defaults.set(hasBeenUsed ? done : waiting, forKey: key)
        return !hasBeenUsed
    }

    static func finish(in defaults: UserDefaults) {
        defaults.set(done, forKey: key)
    }
}

/// A shortcut that the introduction offers.
struct ReadyShortcut: Identifiable, Equatable {
    let choice: ShortcutActionChoice
    let action: ShortcutAction
    var hotKey: ShortcutHotKey
    var isOn: Bool
    /// The user already has it: here it is only shown.
    var isMine = false

    var id: ShortcutActionChoice { choice }

    /// `taken` are the shortcuts of the user. Who has some already knows what they want: nothing is on by itself.
    /// The same letter can be on another key: `keyboard` tells on which one.
    static func all(taken: [ShortcutDefinition], on keyboard: MacKeyboard) -> [ReadyShortcut] {
        func ready(
            _ choice: ShortcutActionChoice, _ action: ShortcutAction, _ code: UInt16, _ label: String, _ modifiers: [ShortcutModifiers], isOn: Bool = false
        ) -> ReadyShortcut {
            if let mine = taken.first(where: { ShortcutActionChoice($0.action) == choice }) {
                return ReadyShortcut(choice: choice, action: mine.action, hotKey: mine.hotKey, isOn: true, isMine: true)
            }
            let code = keyboard.way(to: label.lowercased())?.code ?? code
            let hotKeys = modifiers.map { ShortcutHotKey(keyCode: code, modifiers: $0, keyLabel: label) }
            let free = hotKeys.first { hotKey in !taken.contains { $0.hotKey == hotKey } } ?? hotKeys[0]
            return ReadyShortcut(choice: choice, action: action, hotKey: free, isOn: isOn && taken.isEmpty)
        }
        let letters: [ShortcutModifiers] = [[.command, .option], [.command, .control], [.command, .option, .control], [.command, .option, .shift]]
        return [
            ready(.webSearch, .searchWeb, 49, " ", [.option, .control, [.option, .control], [.option, .shift]], isOn: true),
            ready(.browser, .openDefaultBrowser, 11, "B", letters, isOn: true),
            ready(.terminalCommand, .runTerminalCommand(command: ""), 17, "T", letters),
            ready(.convertFile, .convertFile, 8, "C", letters)
        ]
    }
}

/// Where the things of the introduction are. The unit is that of the desk of the keys.
@MainActor
struct IntroductionLayout: Equatable {
    var size: CGSize

    var unit: CGFloat { min(size.height / 10, size.width / 12.8) }
    /// Half of the screen, in units.
    var half: SIMD2<Double> { SIMD2(size.width / unit, size.height / unit) / 2 }
    var scale: CapsuleScale { CapsuleScale(value: unit / 70) }

    /// From the middle of the screen, upwards.
    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: size.width / 2 + x * unit, y: size.height / 2 - y * unit)
    }

    func place(of point: CGPoint) -> SIMD2<Double> {
        SIMD2(point.x - size.width / 2, size.height / 2 - point.y) / unit
    }

    /// Title and explanation.
    var words: CGRect {
        CGRect(origin: point(-4.9, 3.85), size: CGSize(width: 9.8 * unit, height: 1.2 * unit))
    }

    /// The buttons to go on and to skip.
    var corner: CGRect {
        CGRect(x: size.width - 3.4 * unit, y: 0.5 * unit, width: 3 * unit, height: 0.5 * unit)
    }

    /// The capsule without results, which open below it.
    var field: CGRect {
        let size = CGSize(width: scale(FloatingSearchField.capsuleWidth), height: scale(CapsuleStyle.height))
        return CGRect(origin: CGPoint(x: self.size.width / 2 - size.width / 2, y: point(0, 2.45).y), size: size)
    }

    /// The icon of the capsule.
    var icon: CGPoint {
        CGPoint(x: field.minX + scale(12) + scale(CapsuleStyle.controlSize) / 2, y: field.midY)
    }

    /// The choices, two for each row. The last two are to open the app at login and to go on.
    var tiles: [CGRect] {
        let tile = CGSize(width: 5 * unit, height: 0.7 * unit)
        return (0..<6).map { index in
            CGRect(origin: point(index % 2 == 0 ? -5.08 : 0.08, 2.4 - Double(index / 2) * 0.82), size: tile)
        }
    }
}

/// The first minute with the app. Keys fall on the desk of the user, who presses two of them and sees the search open;
/// then it shows what can be written, and offers the first shortcuts. What happens depends only on the time that is
/// told to it and on what the user does.
@MainActor
final class Introduction: ObservableObject {
    enum Stage { case arrival, press, opening, examples, turn, choice, leaving, over }

    struct End {
        var shortcuts: [ReadyShortcut] = []
        var startsAtLogin: Bool
        var isSkipped = false
    }

    private struct Example {
        let title: String
        let detail: String
        let text: String
        let color: CapsuleColor
        /// How long it lasts, on the music.
        let beats: Double
    }

    /// The music has 96 beats each minute, and what happens after the two keys follows it. The number is also in scripts/make-music.swift.
    static let beat = 0.625

    let layout: IntroductionLayout
    let desk: KeyDesk
    let search: WebSearchModel
    let recorder = HotKeyRecorder()
    /// The one that opens the search.
    let hotKey: ShortcutHotKey
    @Published private(set) var stage = Stage.arrival
    @Published private(set) var title = ""
    @Published private(set) var detail = ""
    @Published private(set) var isCapsuleShown = false
    @Published private(set) var ready: [ReadyShortcut]
    @Published var startsAtLogin: Bool
    @Published private(set) var problem: String?
    @Published private(set) var recording: ShortcutActionChoice?
    /// Another app opened with the same keys.
    @Published private(set) var isShared = false
    @Published var hasMusic = true
    /// All the apps, for when the user writes.
    var applications: [InstalledApplication] { didSet { giveApplications() } }
    /// Where the icon of the app is in the menu bar.
    var icon: CGPoint
    /// At the end the words go away too.
    @Published private(set) var isSilent = false
    /// The capsule needs the keyboard.
    var onTurn: () -> Void = {}
    /// The combination is not waited for anymore.
    var onOpening: () -> Void = {}
    /// The choices, and then the words, are about to go to the icon.
    var onLeaving: () -> Void = {}
    var onSilence: () -> Void = {}
    var onEnd: (End) -> Void = { _ in }
    private let taken: [ShortcutDefinition]
    /// The shortcuts as they were before the user changed them.
    private var offered: [ReadyShortcut]
    private let quickSearch: ShortcutHotKey
    private(set) var now = 0.0
    /// The time from which the next things are counted: that of what is happening, not of the picture that shows it, or
    /// they would be later and later than the music.
    private var moment = 0.0
    private var openedAt = 0.0
    private var script: [(time: Double, act: (Introduction) -> Void)] = []

    init(
        layout: IntroductionLayout, shortcuts: [ShortcutDefinition], applications: [InstalledApplication], options: SearchOptions,
        quickSearch: ShortcutHotKey, startsAtLogin: Bool, isCalm: Bool, keyboard: MacKeyboard = .current(), mac: MacControl = .mac
    ) {
        self.layout = layout
        self.applications = applications
        self.startsAtLogin = startsAtLogin
        taken = shortcuts
        self.quickSearch = quickSearch
        icon = CGPoint(x: layout.size.width - 2 * layout.unit, y: 16)
        let ready = ReadyShortcut.all(taken: shortcuts, on: keyboard)
        self.ready = ready
        offered = ready
        hotKey = ready[0].hotKey
        desk = KeyDesk(modifiers: hotKey.modifiers.symbols.joined(), name: hotKey.keyName, layout: keyboard, half: layout.half, isCalm: isCalm)
        // The examples are shown also to who has turned something off.
        var options = options
        options.calculates = true
        options.startsTimers = true
        search = WebSearchModel(engine: SearchEngine.value(from: .standard), applications: [], options: options, scale: layout.scale, mac: mac)
        giveApplications()
    }

    // MARK: Time

    func begin() {
        desk.pour(leaving: [layout.words, layout.corner].map {
            (layout.place(of: CGPoint(x: $0.midX, y: $0.midY)), SIMD2($0.width, $0.height) / 2 / layout.unit)
        })
        after(desk.isCalm ? 0.3 : 2.3) { $0.desk.gather() }
        after(desk.isCalm ? 0.6 : 2.75) { introduction in
            introduction.stage = .press
            introduction.say(tr("Premi i tasti."), tr("\(introduction.hotKey.modifierNames) e \(introduction.hotKey.keyName) insieme, sulla tua tastiera. O con un clic."))
        }
    }

    func step(by passed: Double) {
        guard stage != .over else { return }
        // After a pause it goes on from where it was.
        now += min(max(passed, 0), 0.1)
        while let next = script.first, next.time <= now {
            script.removeFirst()
            moment = next.time
            next.act(self)
        }
        moment = now
        makeRoom()
        desk.step(to: now)
    }

    private func after(_ delay: Double, _ act: @escaping (Introduction) -> Void) {
        let time = moment + delay
        script.insert((time, act), at: script.firstIndex { $0.time > time } ?? script.endIndex)
    }

    private func say(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    /// The keyboard stays below the results.
    private func makeRoom() {
        guard stage == .examples || stage == .turn else { return }
        let bottom = layout.place(of: CGPoint(x: 0, y: layout.field.minY + search.size.height)).y
        let room = max(0, KeyDesk.keyboardTop - bottom + 0.12)
        if abs(room - desk.room) > 0.01 { desk.makeRoom(room) }
    }

    // MARK: What the user does

    /// The modifiers that are down now.
    func hold(_ flags: NSEvent.ModifierFlags) {
        let modifiers = heldModifiers(in: flags)
        if stage == .press { desk.push(desk.option, !modifiers.isEmpty && modifiers.isSubset(of: hotKey.modifiers), color: .sky) }
        guard stage == .turn else { return }
        // Each side has a mark of its own. A keyboard that does not give it is thought to use the left one.
        for (codes, modifier, left, right) in [
            (MacKeyboard.command, ShortcutModifiers.command, NX_DEVICELCMDKEYMASK, NX_DEVICERCMDKEYMASK), (MacKeyboard.option, .option, NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK),
            (MacKeyboard.control, .control, NX_DEVICELCTLKEYMASK, NX_DEVICERCTLKEYMASK), (MacKeyboard.shift, .shift, NX_DEVICELSHIFTKEYMASK, NX_DEVICERSHIFTKEYMASK)
        ] {
            let isHeld = modifiers.contains(modifier), isRight = flags.rawValue & UInt(right) != 0, isLeft = flags.rawValue & UInt(left) != 0 || !isRight
            desk.hold(codes, left: isHeld && isLeft, right: isHeld && isRight)
        }
        desk.hold(MacKeyboard.function, flags.contains(.function))
    }

    /// Returns true when it used the key, which then does not reach the capsule.
    func keyDown(_ event: NSEvent) -> Bool {
        guard !recorder.isRecording else { return false }
        if recordedHotKey(from: event) == hotKey {
            // The second time it closes the capsule, as it always will.
            if stage == .press { combine() } else if stage == .examples || stage == .turn { choose() }
            return true
        }
        // The menus keep their keys. With ⌘ down, macOS does not say when they come up.
        guard !event.modifierFlags.contains(.command) else {
            if stage == .turn, !event.isARepeat { desk.tap(event.keyCode, for: 0.12) }
            return false
        }
        if stage == .turn { desk.hold(event.keyCode, true) }
        switch (stage, event.keyCode) {
        case (.turn, 53) where !search.query.isEmpty: search.query = ""
        case (_, 53): skip()
        case (.examples, 36), (.examples, 76), (.turn, 36), (.turn, 76), (.choice, 36), (.choice, 76): goOn()
        case (.turn, 125): search.moveSelection(by: 1)
        case (.turn, 126): search.moveSelection(by: -1)
        case (.press, hotKey.keyCode):
            guard !event.isARepeat else { break }
            desk.push(desk.space, true, color: .pink)
            desk.hop(desk.option)
        case (.examples, _):
            // Who writes takes the place of the examples.
            turn()
            desk.hold(event.keyCode, true)
            return false
        case (.turn, _): return false
        // The buttons can be reached with the keyboard.
        case (.choice, _): return false
        default: break
        }
        return true
    }

    func keyUp(_ event: NSEvent) {
        if stage == .press, event.keyCode == hotKey.keyCode { desk.space.press(false) }
        if stage == .turn { desk.hold(event.keyCode, false) }
    }

    /// macOS says when the light of this key changes, and not when it is pressed.
    func capsLock() {
        if stage == .turn { desk.tap(MacKeyboard.capsLock, for: 0.15) }
    }

    /// For who uses the pointer: one key goes down, then the other.
    func click() {
        guard stage == .press else { return }
        desk.push(desk.option, true, color: .sky)
        after(0.16) { $0.combine() }
    }

    /// The two keys are down.
    func combine() {
        guard stage == .press else { return }
        stage = .opening
        openedAt = now
        onOpening()
        desk.option.press(true, color: .sky)
        desk.space.press(true, color: .pink)
        after(0.1) { $0.desk.burst() }
        after(0.28) {
            $0.desk.option.press(false)
            $0.desk.space.press(false)
        }
        let layout = layout, field = layout.field
        after(0.4) {
            $0.desk.merge(
                into: layout.place(of: CGPoint(x: field.midX, y: field.midY)), size: SIMD2(field.width, field.height) / layout.unit,
                icon: layout.place(of: layout.icon), for: 0.85
            )
        }
        after(2 * Self.beat) {
            $0.isCapsuleShown = true
            $0.desk.shine(.pink)
            $0.say(tr("Si apre."), tr("È la ricerca magica. Funziona sopra qualsiasi app."))
        }
        after(1.42) { $0.desk.hideLargeKeys() }
        after(6 * Self.beat) { $0.show(0) }
    }

    /// The window has lost the keyboard: if it happens with the two keys, another app has opened too.
    func loseKeyboard() {
        if stage == .opening, now - openedAt < 1 { isShared = true }
    }

    /// The button of the stage, and Return.
    func goOn() {
        switch stage {
        case .examples: turn()
        case .turn: choose()
        case .choice: finish()
        default: break
        }
    }

    func skip() {
        guard stage != .over, stage != .leaving else { return }
        end(End(startsAtLogin: startsAtLogin, isSkipped: true))
    }

    private func end(_ end: End) {
        recorder.cancel()
        script = []
        stage = .over
        onEnd(end)
    }

    // MARK: Examples

    private var examples: [Example] {
        [
            Example(title: tr("Trova le app."), detail: tr("Bastano le prime lettere, poi Invio."), text: "cal", color: .pink, beats: 4),
            Example(title: tr("Fa i conti."), detail: tr("Invio copia il risultato."), text: tr("15% di 80"), color: .sun, beats: 6),
            Example(title: tr("Tiene il tempo."), detail: tr("Suona quando è ora, anche se la chiudi."), text: tr("timer 10 min tè"), color: .coral, beats: 6),
            Example(title: tr("E molto altro."), detail: tr("Scrivi ? quando vuoi rivedere questa lista."), text: WebSearchModel.guideMark, color: .leaf, beats: 8)
        ]
    }

    private func show(_ index: Int) {
        guard examples.indices.contains(index) else { return turn() }
        let example = examples[index], beat = Self.beat
        stage = .examples
        say(example.title, example.detail)
        desk.shine(example.color)
        var time = 0.75 * beat
        for (count, letter) in example.text.enumerated() {
            after(time) {
                $0.search.query = String(example.text.prefix(count + 1))
                $0.desk.type(String(letter), color: example.color)
            }
            // On the music, but nobody writes with a steady rhythm.
            time += [0.25, 0.125, 0.125][count % 3] * beat
        }
        // Deleted by holding the key, a few letters at a time, just before the next one.
        let step = max(1, example.text.count / 5), left = Array(stride(from: example.text.count - step, to: 0, by: -step))
        let deleting = 0.05 * Double(left.count + 1)
        // Who has longer words has the same time to read.
        let end = max(example.beats, ((time + 1.2 + deleting) / beat).rounded(.up)) * beat
        for (place, count) in left.enumerated() {
            after(end - deleting + 0.05 * Double(place)) { $0.search.query = String(example.text.prefix(count)) }
        }
        after(end - 0.05) { $0.search.query = "" }
        after(end) { $0.show(index + 1) }
    }

    private func turn() {
        script = []
        stage = .turn
        search.query = ""
        giveApplications()
        desk.shine(.sky)
        say(tr("Ora tocca a te."), tr("Scrivi qualcosa: i tasti qui sotto seguono i tuoi. Poi premi Invio."))
        onTurn()
    }

    /// What the capsule will show, for who wants to draw it before its time.
    func rehearsal() -> [WebSearchModel] {
        ["", examples[0].text, WebSearchModel.guideMark].map {
            let model = WebSearchModel(engine: search.engine, applications: search.applications, options: search.options, scale: search.scale)
            model.query = $0
            return model
        }
    }

    /// Until the user writes, only the apps that every Mac has: the others would hide what is being shown.
    private func giveApplications() {
        search.applications = stage == .turn ? applications : applications.filter { $0.url.path.hasPrefix("/System/Applications/") }
    }

    // MARK: The first shortcuts

    private func choose() {
        stage = .choice
        isCapsuleShown = false
        desk.letGo()
        desk.shine(nil)
        desk.makeRoom(0.1)
        lightKeys()
        say(tr("Scegli i tuoi tasti."), tr("Quelli accesi sono le tue prime shortcut. Puoi cambiare tutto anche dopo."))
    }

    func toggle(_ choice: ShortcutActionChoice) {
        guard stage == .choice, let index = ready.firstIndex(where: { $0.choice == choice }), !ready[index].isMine else { return }
        problem = nil
        ready[index].isOn.toggle()
        lightKeys()
        if ready[index].isOn { press(ready[index]) }
    }

    func record(_ choice: ShortcutActionChoice) {
        guard !recorder.isRecording else { return recorder.cancel() }
        guard stage == .choice, let shortcut = ready.first(where: { $0.choice == choice }), !shortcut.isMine else { return }
        problem = nil
        recording = choice
        recorder.start { [weak self] hotKey in
            self?.recording = nil
            if let hotKey { self?.set(hotKey, for: choice) }
        }
    }

    func set(_ hotKey: ShortcutHotKey, for choice: ShortcutActionChoice) {
        guard let index = ready.firstIndex(where: { $0.choice == choice }) else { return }
        let owner = ready.first { $0.choice != choice && $0.hotKey == hotKey }?.choice.title ?? taken.first { $0.hotKey == hotKey }?.name
            ?? (hotKey == quickSearch ? tr("Ricerca rapida") : nil)
        if let owner {
            problem = tr("\(hotKey.displayText) avvia già «\(owner)». Scegli un’altra combinazione.")
            return
        }
        problem = nil
        if choice == .webSearch { isShared = false }
        ready[index].hotKey = hotKey
        ready[index].isOn = true
        lightKeys()
        press(ready[index])
    }

    /// The keys to press. Of those that are on both sides one is enough: two would seem to be needed together.
    private func keys(of shortcut: ReadyShortcut) -> [UInt16] {
        [(ShortcutModifiers.control, MacKeyboard.control), (.option, MacKeyboard.option), (.shift, MacKeyboard.shift), (.command, MacKeyboard.command)]
            .filter { shortcut.hotKey.modifiers.contains($0.0) }.map { $0.1[0] } + [shortcut.hotKey.keyCode]
    }

    /// A key that is in more shortcuts has the color of the first.
    private func lightKeys() {
        var colors: [UInt16: CapsuleColor] = [:]
        for shortcut in ready where shortcut.isOn {
            for key in keys(of: shortcut) where colors[key] == nil { colors[key] = shortcut.choice.color }
        }
        desk.light(colors)
    }

    private func press(_ shortcut: ReadyShortcut) {
        for key in keys(of: shortcut) { desk.tap(key, color: shortcut.choice.color, for: 0.18) }
    }

    /// The user has chosen another language for the keyboard. What is offered keeps its letters, which can be on other keys;
    /// what the user has pressed keeps its keys, which can have other letters.
    func change(to keyboard: MacKeyboard) {
        guard stage != .leaving, stage != .over else { return }
        desk.change(to: keyboard)
        let new = ReadyShortcut.all(taken: taken, on: desk.layout)
        for index in ready.indices where !ready[index].isMine {
            if ready[index].hotKey == offered[index].hotKey {
                ready[index].hotKey = new[index].hotKey
            } else if let letter = desk.layout.letter(on: ready[index].hotKey.keyCode) {
                let old = ready[index].hotKey
                ready[index].hotKey = ShortcutHotKey(keyCode: old.keyCode, modifiers: old.modifiers, keyLabel: letter)
            }
        }
        offered = new
        if stage == .choice { lightKeys() }
    }

    /// How many shortcuts it is about to create.
    var newCount: Int { ready.filter { $0.isOn && !$0.isMine }.count }

    private func finish() {
        guard stage == .choice else { return }
        recorder.cancel()
        onLeaving()
        stage = .leaving
        problem = nil
        say(tr("Io resto qui."), tr("Nella barra dei menu, sempre pronta."))
        let length = desk.leave(to: layout.place(of: icon))
        after(length + 0.35) {
            $0.onSilence()
            $0.isSilent = true
        }
        after(length + 1.05) { $0.end(End(shortcuts: $0.ready.filter { $0.isOn && !$0.isMine }, startsAtLogin: $0.startsAtLogin)) }
    }
}
