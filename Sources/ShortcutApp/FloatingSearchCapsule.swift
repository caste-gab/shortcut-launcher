import AppKit
import SwiftUI

/// Shows one capsule at the pointer, ready for typing, without activating the app.
/// It closes with Esc or when it loses the keyboard.
@MainActor
final class FloatingCapsulePresenter {
    private static let pointerDistance: CGFloat = 14
    private static let edgeDistance: CGFloat = 8

    private let pointerLocation: @MainActor () -> CGPoint
    private var window: FloatingCapsulePanel?

    init(pointerLocation: @escaping @MainActor () -> CGPoint) {
        self.pointerLocation = pointerLocation
    }

    var isOpen: Bool { window != nil }

    /// The chosen size, as far as the screen with the pointer has room for the largest capsule.
    func scale(chosen: CGFloat, fitting largest: CGSize) -> CapsuleScale {
        CapsuleScale(chosen: chosen, fitting: largest, in: area(around: pointerLocation()).size)
    }

    private func area(around pointer: CGPoint) -> CGRect {
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        return (screen?.visibleFrame ?? .zero).insetBy(dx: Self.edgeDistance, dy: Self.edgeDistance)
    }

    /// `size` is the largest the capsule can become. Its window never changes: a window that follows the
    /// results moves in steps, and shows the content in the wrong place for a moment.
    /// `onKeyDown` returns true for the keys it used.
    func show(
        size: CGSize,
        onKeyDown: @escaping (NSEvent) -> Bool,
        onModifiersChange: @escaping (NSEvent.ModifierFlags) -> Void = { _ in },
        content: some View
    ) {
        close()
        let pointer = pointerLocation()
        let area = area(around: pointer)
        // The results open below the field, which stays where it is: near the bottom of the screen the
        // capsule starts higher, to leave them room.
        let top = min(max(pointer.y - Self.pointerDistance, area.minY + size.height), area.maxY)
        let frame = CGRect(
            x: min(max(pointer.x - size.width / 2, area.minX), max(area.minX, area.maxX - size.width)),
            y: top - size.height,
            width: size.width,
            height: size.height
        )
        let margin = TerminalCapsuleMetrics.shadowMargin
        let panel = FloatingCapsulePanel(contentRect: frame.insetBy(dx: -margin, dy: -margin))
        panel.onModifiersChange = onModifiersChange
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

    func close() {
        guard let panel = window else { return }
        // Closing takes the keyboard away from the panel, which asks to close again.
        window = nil
        panel.orderOut(nil)
    }
}

/// The black glass around the content of a search capsule. Only its height changes, smoothly, and the
/// field stays at the top.
struct FloatingSearchSurface: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.capsuleScale) private var scale
    let size: CGSize

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: scale(CapsuleStyle.height) / 2, style: .circular)
    }

    func body(content: Content) -> some View {
        content
            // The results change at once: only the edge below them moves.
            .transaction { $0.animation = nil }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .modifier(FloatingCapsuleSurface(shape: shape, isFocused: true))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: size.height)
            .padding(TerminalCapsuleMetrics.shadowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The search field of a floating capsule. The presenter gives it the keyboard.
struct FloatingSearchField: View {
    static let capsuleWidth: CGFloat = 340

    @Environment(\.capsuleScale) private var scale
    let label: String
    let placeholder: String
    var systemImage = "magnifyingglass"
    @Binding var text: String

    var body: some View {
        HStack(spacing: scale(10)) {
            CapsuleChip(systemImage: systemImage)
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: scale.font(14), weight: .medium))
                .foregroundStyle(.white)
                .accessibilityLabel(label)
                .background(alignment: .leading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: scale.font(14), weight: .medium))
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
