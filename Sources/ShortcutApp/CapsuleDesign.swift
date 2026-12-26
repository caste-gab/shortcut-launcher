import AppKit
import SwiftUI

/// The look of the Terminal capsule, shared by every screen: black glass, thin light borders,
/// round icon chips, and white reserved for the main action or the current choice.
enum CapsuleStyle {
    static let height: CGFloat = 44
    static let rowHeight: CGFloat = 48
    static let controlSize: CGFloat = 28
    static let inset: CGFloat = 8
    static let spacing: CGFloat = 8
    static let windowMargin: CGFloat = 16

    /// Black over the blurred background, so text stays readable on any desktop picture.
    static let glassOpacity = 0.78
    static let fillOpacity = 0.07
    static let hoverFillOpacity = 0.12
    static let secondaryTextOpacity = 0.66

    static let glass = Color.black.opacity(glassOpacity)
    static let secondaryText = Color.white.opacity(secondaryTextOpacity)
    static let onWhite = Color.black.opacity(0.9)
    static let warning = Color.orange

    /// Every window is dark like the capsule, whatever the system theme.
    static var appearance: NSAppearance? { NSAppearance(named: .darkAqua) }

    @MainActor
    static func apply(to window: NSWindow) {
        window.appearance = appearance
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .black
    }
}

/// How much larger or smaller than normal a floating capsule is. The windows of the app keep their size.
struct CapsuleScale: Equatable, Sendable {
    var value: CGFloat = 1

    init(value: CGFloat = 1) {
        self.value = value
    }

    /// The chosen size, or the largest one that keeps the whole capsule in the area.
    init(chosen: CGFloat, fitting largest: CGSize, in area: CGSize) {
        value = min(chosen, area.width / largest.width, area.height / largest.height)
    }

    func callAsFunction(_ length: CGFloat) -> CGFloat {
        (length * value).rounded()
    }

    /// Text stops shrinking at 10 points, so the smallest capsule stays readable.
    func font(_ size: CGFloat) -> CGFloat {
        max(10, size * value)
    }
}

private struct CapsuleScaleKey: EnvironmentKey {
    static let defaultValue = CapsuleScale()
}

extension EnvironmentValues {
    /// Set by the floating capsules for the pieces they share with the windows.
    var capsuleScale: CapsuleScale {
        get { self[CapsuleScaleKey.self] }
        set { self[CapsuleScaleKey.self] = newValue }
    }
}

/// Black glass behind a whole window or sheet.
struct CapsuleWindowBackground: View {
    var body: some View {
        BlurredDesktop()
            .overlay(CapsuleStyle.glass)
            .ignoresSafeArea()
    }

    private struct BlurredDesktop: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.blendingMode = .behindWindow
            view.state = .active
            return view
        }

        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

/// A capsule floating on the desktop: the Terminal capsule, the conversion ring, its status.
struct FloatingCapsuleSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var isFocused = false

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(shape.fill(CapsuleStyle.glass))
                    .shadow(color: .black.opacity(0.34), radius: 10, x: 0, y: 4)
            }
            .overlay(
                shape.strokeBorder(
                    Color.white.opacity(isFocused ? 0.46 : 0.26),
                    lineWidth: 1
                )
            )
    }
}

/// A capsule inside a window: a shortcut, a field, a setting.
struct CapsuleRowSurface: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    var isHovered = false
    var isFocused = false

    // Continuous corners leave a stray vertical line at each end when the radius is half the height.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CapsuleStyle.height / 2, style: .circular)
    }

    private var borderOpacity: Double {
        if isFocused { return contrast == .increased ? 0.9 : 0.46 }
        if contrast == .increased { return 0.6 }
        return isHovered ? 0.26 : 0.14
    }

    func body(content: Content) -> some View {
        content
            .background(
                shape.fill(.white.opacity(
                    isHovered || isFocused ? CapsuleStyle.hoverFillOpacity : CapsuleStyle.fillOpacity
                ))
            )
            .overlay(shape.strokeBorder(.white.opacity(borderOpacity), lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

/// The round icon at the start of a capsule. White when it marks the current choice.
struct CapsuleChip: View {
    @Environment(\.capsuleScale) private var scale
    let systemImage: String
    var isSelected = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: scale.font(12), weight: .semibold))
            .foregroundStyle(isSelected ? CapsuleStyle.onWhite : .white.opacity(0.9))
            .frame(width: scale(CapsuleStyle.controlSize), height: scale(CapsuleStyle.controlSize))
            .background(.white.opacity(isSelected ? 1 : 0.1), in: Circle())
            .accessibilityHidden(true)
    }
}

/// A key combination, such as ⌘ ⌥ M.
struct CapsuleKeys: View {
    @Environment(\.capsuleScale) private var scale
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: scale.font(11), weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, scale(9))
            .frame(height: scale(24))
            .background(.white.opacity(0.1), in: Capsule())
    }
}

/// Title and explanation of a capsule, on one or two levels.
struct CapsuleLabel: View {
    @Environment(\.capsuleScale) private var scale
    let title: String
    var detail: String?
    var detailLines: Int? = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: scale.font(13), weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(.system(size: scale.font(11)))
                    .foregroundStyle(CapsuleStyle.secondaryText)
                    .lineLimit(detailLines)
                    .fixedSize(horizontal: false, vertical: detailLines == nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What an empty screen says and, when useful, the action that fills it.
struct CapsuleMessage: View {
    let systemImage: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 56, height: 56)
                .background(.white.opacity(0.1), in: Circle())
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(CapsuleStyle.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 390)
        }
    }
}

/// The choice in use. Clicking it lists the others.
struct ChoiceMenu<Choice: Hashable>: View {
    let label: String
    @Binding var selection: Choice
    let choices: [Choice]
    let title: (Choice) -> String

    var body: some View {
        Menu {
            ForEach(choices, id: \.self) { choice in
                Toggle(title(choice), isOn: Binding(get: { selection == choice }, set: { _ in selection = choice }))
            }
            // The switches of the settings are not allowed in a menu, which would disable its items.
            .toggleStyle(.automatic)
        } label: {
            HStack(spacing: 6) {
                Text(title(selection))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(CapsuleButtonStyle())
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(title(selection))
    }
}

@MainActor
final class CapsuleHover: ObservableObject {
    @Published var isInside = false
}

struct CapsuleButtonStyle: ButtonStyle {
    enum Kind {
        /// The one action the screen is about.
        case primary
        case secondary
        /// Icon without a background until the pointer reaches it.
        case quiet
    }

    var kind = Kind.secondary
    var isRound = false

    func makeBody(configuration: Configuration) -> some View {
        CapsuleButtonBody(configuration: configuration, kind: kind, isRound: isRound)
    }
}

private struct CapsuleButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: CapsuleButtonStyle.Kind
    let isRound: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.capsuleScale) private var scale
    @StateObject private var hover = CapsuleHover()

    private var fill: Color {
        let level = !isEnabled ? 0 : configuration.isPressed ? 2 : hover.isInside ? 1 : 0
        return switch kind {
        case .primary: .white.opacity([1, 0.88, 0.76][level])
        case .secondary: .white.opacity([0.12, 0.2, 0.28][level])
        case .quiet: .white.opacity([0, 0.12, 0.2][level])
        }
    }

    var body: some View {
        configuration.label
            .font(.system(size: scale.font(12), weight: kind == .primary ? .bold : .semibold))
            .lineLimit(1)
            .foregroundStyle(kind == .primary ? CapsuleStyle.onWhite : .white.opacity(kind == .quiet ? 0.8 : 1))
            .padding(.horizontal, isRound ? 0 : scale(13))
            .frame(width: isRound ? scale(CapsuleStyle.controlSize) : nil, height: scale(CapsuleStyle.controlSize))
            .background(fill, in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .onHover { hover.isInside = $0 }
            .animation(.easeOut(duration: 0.15), value: hover.isInside)
    }
}

/// Lets a single click reach the buttons even when the capsule does not have the keyboard.
final class FloatingCapsuleHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The window of a floating capsule.
final class FloatingCapsulePanel: NSPanel {
    /// Returns true when it used the key, which then does not reach the capsule.
    var onKeyDown: ((NSEvent) -> Bool)?
    var onModifiersChange: ((NSEvent.ModifierFlags) -> Void)?
    var onBecomeKey: (() -> Void)?
    var onResignKey: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            // Takes the keyboard without activating the app, so other windows stay where they are.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        // Panels disappear by default when another app becomes active.
        hidesOnDeactivate = false
        appearance = CapsuleStyle.appearance
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onBecomeKey?()
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    override func sendEvent(_ event: NSEvent) {
        let isComposingText = (firstResponder as? NSTextView)?.hasMarkedText() == true
        if event.type == .keyDown, !isComposingText, onKeyDown?(event) == true { return }
        if event.type == .flagsChanged { onModifiersChange?(event.modifierFlags) }
        super.sendEvent(event)
    }
}
