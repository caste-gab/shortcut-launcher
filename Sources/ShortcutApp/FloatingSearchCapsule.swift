import AppKit
import SwiftUI

/// Shows one capsule at the pointer, ready for typing, without activating the app.
/// It closes with Esc or when it loses the keyboard.
@MainActor
final class FloatingCapsulePresenter {
    private let pointerLocation: @MainActor () -> CGPoint
    private var window: FloatingCapsulePanel?
    private var frame: ((CGSize) -> CGRect)?

    init(pointerLocation: @escaping @MainActor () -> CGPoint) {
        self.pointerLocation = pointerLocation
    }

    var isOpen: Bool { window != nil }

    /// `onKeyDown` returns true for the keys it used.
    func show(
        size: CGSize,
        tallest: CGFloat,
        onKeyDown: @escaping (NSEvent) -> Bool,
        content: some View
    ) {
        close()
        let pointer = pointerLocation()
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let placement = TerminalCapsulePlacement(pointer: pointer, visibleFrame: screen?.visibleFrame ?? .zero)
        let frame: (CGSize) -> CGRect = { size in
            placement
                .frame(for: size, tallest: tallest)
                .insetBy(dx: -TerminalCapsuleMetrics.shadowMargin, dy: -TerminalCapsuleMetrics.shadowMargin)
        }
        self.frame = frame

        let panel = FloatingCapsulePanel(contentRect: frame(size))
        panel.onKeyDown = { [weak self] event in
            guard event.keyCode == 53 else { return onKeyDown(event) }
            self?.close()
            return true
        }
        panel.onResignKey = { [weak self] in self?.close() }
        let hostingView = FloatingCapsuleHostingView(rootView: content)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        window = panel
        panel.makeKeyAndOrderFront(nil)
        // SwiftUI focuses the field later, or never when the window is not key yet: letters would be lost.
        hostingView.layoutSubtreeIfNeeded()
        panel.makeFirstResponder(Self.textField(in: hostingView))
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(textField(in:)).first
    }

    /// Grows or shrinks around the place where the capsule opened.
    func resize(to size: CGSize) {
        guard let window, let frame else { return }
        window.setFrame(frame(size), display: true)
    }

    func close() {
        guard let panel = window else { return }
        // Closing takes the keyboard away from the panel, which asks to close again.
        window = nil
        frame = nil
        panel.orderOut(nil)
    }
}

/// The search field of a floating capsule. The presenter gives it the keyboard.
struct FloatingSearchField: View {
    static let capsuleWidth: CGFloat = 340

    let label: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            CapsuleChip(systemImage: "magnifyingglass")
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .accessibilityLabel(label)
                .background(alignment: .leading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(CapsuleStyle.secondaryText)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                }
        }
    }
}

/// How well a name answers a search: 0 when it starts with it, 1 when one of its words does,
/// 2 when it only contains it. Case and accents do not matter.
func searchRank(of name: String, for term: String) -> Int? {
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    if name.range(of: term, options: options.union(.anchored)) != nil { return 0 }
    let words = name.split { !$0.isLetter && !$0.isNumber }
    if words.contains(where: { $0.range(of: term, options: options.union(.anchored)) != nil }) { return 1 }
    return name.range(of: term, options: options) != nil ? 2 : nil
}
