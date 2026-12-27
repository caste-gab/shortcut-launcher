import AppKit
import ShortcutCore
import SwiftUI

/// The window with the list of the shortcuts, where ⌘Z takes back what was done to the list.
@MainActor
final class MainWindow: NSObject, NSWindowDelegate {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 620, height: 460),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    private let undoManager: UndoManager

    init(model: ShortcutAppModel, openSettings: @escaping () -> Void) {
        undoManager = model.undoManager
        super.init()
        window.title = tr("Le tue shortcut")
        window.isReleasedWhenClosed = false
        // Before its content, which asks for the undo manager at once: the window then keeps the one it was given.
        window.delegate = self
        window.contentView = NSHostingView(rootView: ShortcutHomeView(model: model, openSettings: openSettings))
        CapsuleStyle.apply(to: window)
        window.center()
        model.onListStep = { [weak self] in self?.forgetTyping() }
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        undoManager
    }

    /// The search field keeps the steps of its own text, and ⌘Z would take back those first, even if they are older
    /// than what was done to the list.
    private func forgetTyping() {
        guard let typing = window.firstResponder?.undoManager, typing !== undoManager else { return }
        typing.removeAllActions()
    }
}
