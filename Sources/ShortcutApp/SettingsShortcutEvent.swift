import AppKit
import Combine
import ShortcutCore

func settingsShortcutMatches(_ event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags
    return modifiers.contains(.command)
        && !modifiers.contains(.option)
        && !modifiers.contains(.control)
        && event.characters == ","
}

/// The hotkey pressed by the user, or nil without modifiers and for "⌘,", which opens the settings.
func recordedHotKey(from event: NSEvent) -> ShortcutHotKey? {
    let modifiers = heldModifiers(in: event)
    guard !modifiers.isEmpty, !settingsShortcutMatches(event) else { return nil }
    return ShortcutHotKey(
        keyCode: event.keyCode,
        modifiers: modifiers,
        // Without a character the hotkey shows the number of the key.
        keyLabel: event.charactersIgnoringModifiers?.uppercased() ?? ""
    )
}

private func heldModifiers(in event: NSEvent) -> ShortcutModifiers {
    var modifiers: ShortcutModifiers = []
    if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
    if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
    if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
    if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
    return modifiers
}

/// The hotkey that opens a file in its app, while Return shows it in the capsule. It works only there.
enum OpenFileHotKey {
    static let key = "openFileHotKey"
    static let initial = ShortcutHotKey(keyCode: 37, modifiers: .command, keyLabel: "L")

    static func value(from defaults: UserDefaults) -> ShortcutHotKey {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ShortcutHotKey.self, from: $0) } ?? initial
    }

    static func save(_ hotKey: ShortcutHotKey, to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(hotKey), forKey: key)
    }

    /// Whether the capsule does not need these keys for the text, the list, and the files.
    static func isFree(_ hotKey: ShortcutHotKey) -> Bool {
        // Return, Delete, Esc, and the arrows.
        guard ![36, 76, 51, 53, 123, 124, 125, 126].contains(hotKey.keyCode) else { return false }
        // Shift alone writes a capital letter.
        guard hotKey.modifiers != .shift else { return false }
        let isCommand = hotKey.modifiers == .command || hotKey.modifiers == [.command, .shift]
        return !isCommand || !["A", "C", "V", "X", "Z", "W", "Q"].contains(hotKey.keyLabel.uppercased())
    }
}

/// Waits for one key combination and keeps every key away from the text fields meanwhile.
/// Esc or closing the window cancels. Other windows may take the keyboard for a moment, as
/// apps that react to a held modifier do, without losing the choice.
@MainActor
final class HotKeyRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    /// What to show while waiting: the modifiers held so far, or the request to press the keys.
    @Published private(set) var title = HotKeyRecorder.request
    /// The modifiers that are down now.
    @Published private(set) var held: ShortcutModifiers = []
    private static var request: String { tr("Premi la combinazione…") }

    private var keyMonitor: Any?
    private var observers: Set<AnyCancellable> = []
    private var isListening = false
    private var onListening: ((Bool) -> Void)?
    private var onEnd: ((ShortcutHotKey?) -> Void)?

    /// `onListening` is true while the keys pressed belong to the choice, so not when another app is
    /// active. `onEnd` receives nil when the user cancels.
    func start(
        in window: NSWindow? = NSApplication.shared.keyWindow,
        onListening: ((Bool) -> Void)? = nil,
        onEnd: @escaping (ShortcutHotKey?) -> Void
    ) {
        cancel()
        // Clicking a button leaves the cursor in the text field, which would receive the keys.
        window?.makeFirstResponder(nil)
        self.onListening = onListening
        self.onEnd = onEnd
        title = Self.request
        held = []
        isRecording = true
        setListening(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }
        let center = NotificationCenter.default
        center.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in self?.setListening(false) }
            .store(in: &observers)
        center.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.setListening(true) }
            .store(in: &observers)
        if let window {
            center.publisher(for: NSWindow.willCloseNotification, object: window)
                .sink { [weak self] _ in self?.cancel() }
                .store(in: &observers)
        }
    }

    func cancel() {
        end(with: nil)
    }

    /// Returns the event when it is not part of the choice.
    private func handle(_ event: NSEvent) -> NSEvent? {
        if event.type == .flagsChanged {
            held = heldModifiers(in: event)
            let symbols = held.symbols
            title = symbols.isEmpty ? Self.request : (symbols + ["…"]).joined(separator: " ")
            return event
        }
        if let hotKey = recordedHotKey(from: event) {
            end(with: hotKey)
            return nil
        }
        // The settings and the menu commands keep their hotkeys.
        if event.modifierFlags.contains(.command) { return event }
        if event.keyCode == 53 { cancel() }
        return nil
    }

    private func setListening(_ listening: Bool) {
        guard isRecording, listening != isListening else { return }
        isListening = listening
        onListening?(listening)
    }

    private func end(with hotKey: ShortcutHotKey?) {
        guard isRecording else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        observers = []
        let (onListening, onEnd) = (onListening, onEnd)
        self.onListening = nil
        self.onEnd = nil
        let wasListening = isListening
        isListening = false
        isRecording = false
        onEnd?(hotKey)
        if wasListening { onListening?(false) }
    }
}

func makeSettingsMenuItem(action: Selector, target: AnyObject) -> NSMenuItem {
    let item = NSMenuItem(title: tr("Impostazioni… ⌘,"), action: action, keyEquivalent: "")
    item.target = target
    return item
}

func makeWindowMenu() -> NSMenu {
    let menu = NSMenu(title: tr("Finestra"))
    let closeWindowItem = NSMenuItem(
        title: tr("Chiudi finestra"),
        action: #selector(NSWindow.performClose(_:)),
        keyEquivalent: "w"
    )
    closeWindowItem.keyEquivalentModifierMask = [.command]
    menu.addItem(closeWindowItem)
    return menu
}
