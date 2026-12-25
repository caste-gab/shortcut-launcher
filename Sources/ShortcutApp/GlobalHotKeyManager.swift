import Carbon
import ShortcutCore

final class GlobalHotKeyManager {
    /// Shortcuts are numbered from 1, so the quick search never shares a number with them.
    static let quickSearchID = UInt32.max

    var onTrigger: ((UUID) -> Void)?
    var onQuickSearch: (() -> Void)?

    private var eventHandler: EventHandlerRef?
    private var registrations: [UUID: [EventHotKeyRef]] = [:]
    private var shortcutIDs: [UInt32: UUID] = [:]
    private var failedNames: [UUID: String] = [:]
    private var quickSearchRegistration: EventHotKeyRef?

    init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                let result = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard result == noErr else { return result }
                let manager = Unmanaged<GlobalHotKeyManager>
                    .fromOpaque(userData)
                    .takeUnretainedValue()
                manager.trigger(id: hotKeyID.id)
                return noErr
            },
            1,
            &eventType,
            context,
            &eventHandler
        )
        if status != noErr { eventHandler = nil }
    }

    /// Replaces the hotkeys of the shortcuts. It also frees the one of the quick search, so a shortcut
    /// that wants it gets it: call `registerQuickSearch` afterwards.
    @discardableResult
    func register(_ shortcuts: [ShortcutDefinition]) -> [String] {
        unregisterAll()
        guard eventHandler != nil else {
            for shortcut in shortcuts {
                failedNames[shortcut.id] = shortcut.name
            }
            return shortcuts.map(\.name)
        }

        for (index, shortcut) in shortcuts.enumerated() {
            let id = UInt32(index + 1)
            if let registration = register(shortcut.hotKey, id: id) {
                registrations[shortcut.id, default: []].append(registration)
                shortcutIDs[id] = shortcut.id
            } else {
                failedNames[shortcut.id] = shortcut.name
            }
        }
        return shortcuts.compactMap { failedNames[$0.id] }
    }

    /// Returns false when the hotkey is already taken.
    func registerQuickSearch(_ hotKey: ShortcutHotKey) -> Bool {
        unregisterQuickSearch()
        guard eventHandler != nil else { return false }
        quickSearchRegistration = register(hotKey, id: Self.quickSearchID)
        return quickSearchRegistration != nil
    }

    func unregisterQuickSearch() {
        if let quickSearchRegistration { UnregisterEventHotKey(quickSearchRegistration) }
        quickSearchRegistration = nil
    }

    private func register(_ hotKey: ShortcutHotKey, id: UInt32) -> EventHotKeyRef? {
        var modifiers: UInt32 = 0
        if hotKey.modifiers.contains(.command) { modifiers |= UInt32(cmdKey) }
        if hotKey.modifiers.contains(.option) { modifiers |= UInt32(optionKey) }
        if hotKey.modifiers.contains(.control) { modifiers |= UInt32(controlKey) }
        if hotKey.modifiers.contains(.shift) { modifiers |= UInt32(shiftKey) }

        var registration: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(hotKey.keyCode),
            modifiers,
            EventHotKeyID(signature: 0x5348544B, id: id),
            GetApplicationEventTarget(),
            0,
            &registration
        )
        return status == noErr ? registration : nil
    }

    @discardableResult
    func unregister(shortcutID: UUID) -> [String] {
        registrations.removeValue(forKey: shortcutID)?.forEach { UnregisterEventHotKey($0) }
        shortcutIDs = shortcutIDs.filter { $0.value != shortcutID }
        failedNames.removeValue(forKey: shortcutID)
        return failedNames.values.sorted()
    }

    private func trigger(id: UInt32) {
        if id == Self.quickSearchID {
            onQuickSearch?()
            return
        }
        guard let shortcutID = shortcutIDs[id] else { return }
        onTrigger?(shortcutID)
    }

    private func unregisterAll() {
        unregisterQuickSearch()
        registrations.values.flatMap { $0 }.forEach { UnregisterEventHotKey($0) }
        registrations.removeAll()
        shortcutIDs.removeAll()
        failedNames.removeAll()
    }

    deinit {
        unregisterAll()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
}
