import AppKit
import SwiftUI

/// Where the capsule is in its window, from the top left corner, and where it goes when it becomes larger.
struct CapsulePlaces: Equatable {
    var normal = CGPoint.zero
    var expanded = CGPoint.zero
    var expandedSize = CGSize.zero
}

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
    /// With `expandedSize` there is also room for a larger capsule, around the same place.
    /// `onKeyDown` returns true for the keys it used. While it is pinned, the capsule stays without the keyboard.
    func show(
        size: CGSize,
        expandedSize: CGSize = .zero,
        isPinned: @escaping () -> Bool = { false },
        onKeyDown: @escaping (NSEvent) -> Bool,
        onModifiersChange: @escaping (NSEvent.ModifierFlags) -> Void = { _ in },
        onBecomeKey: @escaping () -> Void = {},
        content: (CapsulePlaces) -> some View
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
        let larger = CGSize(width: min(expandedSize.width, area.width), height: min(expandedSize.height, area.height))
        let expanded = expandedSize == .zero ? frame : CGRect(
            x: min(max(frame.midX - larger.width / 2, area.minX), area.maxX - larger.width),
            y: max(top - larger.height, area.minY),
            width: larger.width,
            height: larger.height
        )
        let whole = frame.union(expanded)
        func place(of part: CGRect) -> CGPoint { CGPoint(x: part.minX - whole.minX, y: whole.maxY - part.maxY) }
        let margin = TerminalCapsuleMetrics.shadowMargin
        let panel = FloatingCapsulePanel(contentRect: whole.insetBy(dx: -margin, dy: -margin))
        panel.onModifiersChange = onModifiersChange
        panel.onBecomeKey = onBecomeKey
        panel.onKeyDown = { [weak self] event in
            if onKeyDown(event) { return true }
            guard event.keyCode == 53 else { return false }
            self?.close()
            return true
        }
        panel.onResignKey = { [weak self] in if !isPinned() { self?.close() } }
        let hostingView = FloatingCapsuleHostingView(
            rootView: content(CapsulePlaces(normal: place(of: frame), expanded: place(of: expanded), expandedSize: expanded.size))
        )
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        window = panel
        panel.makeKeyAndOrderFront(nil)
        panel.focusTextField()
    }

    var hasKeyboard: Bool { window?.isKeyWindow == true }

    func takeKeyboard() {
        window?.makeKey()
    }

    /// Moves the file the user is looking at.
    func scrollPage(isUp: Bool) {
        func content(in view: NSView) -> FileContentView? {
            view as? FileContentView ?? view.subviews.lazy.compactMap(content(in:)).first
        }
        window?.contentView.flatMap(content(in:))?.scrollPage(isUp: isUp)
    }

    /// Goes back to the field, with the cursor after its text.
    func focusField() {
        window?.focusTextField()
        // SwiftUI may still have to put the field back.
        guard let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor else {
            Task { @MainActor [weak window] in window?.focusTextField() }
            return
        }
    }

    func close() {
        guard let panel = window else { return }
        // Closing takes the keyboard away from the panel, which asks to close again.
        window = nil
        panel.orderOut(nil)
    }
}

/// The black glass around the content of a search capsule. Its height follows the results, smoothly, and the
/// field stays at the top. It becomes wider only to show something else in the same place.
struct FloatingSearchSurface: ViewModifier {
    @Environment(\.capsuleScale) private var scale
    let size: CGSize
    var place = CGPoint.zero
    var isExpanded = false

    private var animation: Animation? {
        guard Motion.isOn else { return nil }
        return isExpanded ? .spring(response: 0.36, dampingFraction: 0.8) : .easeOut(duration: 0.16)
    }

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
            .modifier(PopIn())
            .offset(x: place.x, y: place.y)
            .animation(animation, value: size)
            .padding(TerminalCapsuleMetrics.shadowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            CapsuleChip(systemImage: systemImage, color: systemImage == "magnifyingglass" ? .pink : .sun)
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
