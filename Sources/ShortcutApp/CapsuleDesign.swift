import AppKit
import ShortcutCore
import SwiftUI

/// How colorful the app is.
enum AppLook: String, CaseIterable, Identifiable {
    /// Windows with the bright backgrounds of the website, and black capsules on them.
    case windows
    /// Dark windows, with a color for each kind of thing.
    case icons
    case dark

    static let key = "appLook"
    /// The look until the user chooses one.
    static let initial = AppLook.dark

    static func value(from defaults: UserDefaults) -> AppLook {
        defaults.string(forKey: key).flatMap(AppLook.init) ?? initial
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .windows: tr("Finestre a colori")
        case .icons: tr("Icone a colori")
        case .dark: tr("Scuro")
        }
    }
}

/// The colors of the website.
enum CapsuleColor: CaseIterable {
    case sky, sun, coral, leaf, pink

    /// Red, green, and blue, from 0 to 1.
    var parts: [Double] {
        let bytes: [Double] = switch self {
        case .sky: [115, 200, 249]
        case .sun: [254, 206, 51]
        case .coral: [255, 136, 112]
        case .leaf: [90, 220, 131]
        case .pink: [252, 170, 209]
        }
        return bytes.map { $0 / 255 }
    }

    var color: Color { Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2]) }
}

/// The small movements of the app. The user can turn them off here, or for the whole Mac.
@MainActor
enum Motion {
    static let key = "animations"

    static var isOn: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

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

    /// What is in a window is dark like the capsule, whatever the system theme.
    static var appearance: NSAppearance? { NSAppearance(named: .darkAqua) }

    /// To call again when the content or the look changes.
    @MainActor
    static func apply(to window: NSWindow) {
        // Only the title is drawn on the bright background: it needs dark letters.
        window.appearance = AppLook.value(from: .standard) == .windows ? NSAppearance(named: .aqua) : appearance
        window.contentView?.appearance = appearance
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

private struct IsOnColorKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether what is drawn here lies directly on a bright window. Capsules are black, so it is false in them.
    var isOnColor: Bool {
        get { self[IsOnColorKey.self] }
        set { self[IsOnColorKey.self] = newValue }
    }
}

/// Text written on a window instead of in a capsule: black on the bright ones, white on the others.
struct WindowText: ShapeStyle {
    enum Kind { case main, secondary, warning }

    static let inkOpacity = 0.92
    static let secondaryInkOpacity = 0.74

    var kind = Kind.main

    func resolve(in environment: EnvironmentValues) -> Color {
        switch (kind, environment.isOnColor) {
        case (.main, true): .black.opacity(Self.inkOpacity)
        case (.secondary, true): .black.opacity(Self.secondaryInkOpacity)
        case (.warning, true): Color(.sRGB, red: 0.5, green: 0, blue: 0.05)
        case (.main, false): .white
        case (.secondary, false): CapsuleStyle.secondaryText
        case (.warning, false): CapsuleStyle.warning
        }
    }
}

extension View {
    /// Makes this the content of a whole window or sheet, which has this color when the windows are colorful.
    func capsuleWindow(_ color: CapsuleColor) -> some View {
        modifier(CapsuleWindow(color: color))
    }
}

private struct CapsuleWindow: ViewModifier {
    @AppStorage(AppLook.key) private var look = AppLook.initial
    let color: CapsuleColor

    func body(content: Content) -> some View {
        content
            .environment(\.isOnColor, look == .windows)
            .environment(\.colorScheme, .dark)
            .background(CapsuleWindowBackground(color: color))
    }
}

/// Behind a whole window or sheet: its color, or black glass.
struct CapsuleWindowBackground: View {
    @AppStorage(AppLook.key) private var look = AppLook.initial
    let color: CapsuleColor

    var body: some View {
        if look == .windows {
            color.color
                .animation(Motion.isOn ? .easeInOut(duration: 0.25) : nil, value: color)
                .ignoresSafeArea()
        } else {
            BlurredDesktop()
                .overlay(CapsuleStyle.glass)
                .ignoresSafeArea()
        }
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
    @Environment(\.isOnColor) private var isOnColor
    var isHovered = false
    var isFocused = false

    // Continuous corners leave a stray vertical line at each end when the radius is half the height.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CapsuleStyle.height / 2, style: .circular)
    }

    private var borderOpacity: Double {
        if isFocused { return contrast == .increased || isOnColor ? 0.9 : 0.46 }
        if contrast == .increased { return 0.6 }
        return isHovered ? 0.26 : 0.14
    }

    private var fill: Color {
        let isActive = isHovered || isFocused
        if isOnColor { return Color(white: isFocused ? 0.22 : isHovered ? 0.14 : 0.03) }
        return .white.opacity(isActive ? CapsuleStyle.hoverFillOpacity : CapsuleStyle.fillOpacity)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.isOnColor, false)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(.white.opacity(borderOpacity), lineWidth: 1))
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

/// The round icon at the start of a capsule. White when it marks the current choice.
struct CapsuleChip: View {
    @Environment(\.capsuleScale) private var scale
    @AppStorage(AppLook.key) private var look = AppLook.initial
    let systemImage: String
    let color: CapsuleColor
    var isSelected = false

    private var fill: Color {
        isSelected ? .white : look == .dark ? .white.opacity(0.1) : color.color
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: scale.font(12), weight: .semibold))
            .foregroundStyle(isSelected || look != .dark ? CapsuleStyle.onWhite : .white.opacity(0.9))
            .frame(width: scale(CapsuleStyle.controlSize), height: scale(CapsuleStyle.controlSize))
            .background(fill, in: Circle())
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
    @Environment(\.isOnColor) private var isOnColor
    let systemImage: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 56, height: 56)
                .background(isOnColor ? .black : .white.opacity(0.1), in: Circle())
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WindowText())
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(WindowText(kind: .secondary))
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
    @Environment(\.isOnColor) private var isOnColor
    @StateObject private var hover = CapsuleHover()

    private var fill: Color {
        let level = !isEnabled ? 0 : configuration.isPressed ? 2 : hover.isInside ? 1 : 0
        if isOnColor {
            return switch kind {
            case .primary: Color(white: [0.03, 0.2, 0.3][level])
            case .secondary: .black.opacity([0.12, 0.2, 0.28][level])
            case .quiet: .black.opacity([0, 0.1, 0.18][level])
            }
        }
        return switch kind {
        case .primary: .white.opacity([1, 0.88, 0.76][level])
        case .secondary: .white.opacity([0.12, 0.2, 0.28][level])
        case .quiet: .white.opacity([0, 0.12, 0.2][level])
        }
    }

    private var text: Color {
        if isOnColor { return kind == .primary ? .white : .black.opacity(WindowText.inkOpacity) }
        return kind == .primary ? CapsuleStyle.onWhite : .white.opacity(kind == .quiet ? 0.8 : 1)
    }

    var body: some View {
        configuration.label
            .font(.system(size: scale.font(12), weight: kind == .primary ? .bold : .semibold))
            .lineLimit(1)
            .foregroundStyle(text)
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

private struct PopsInKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False for a capsule that appears in the place of something that has already moved.
    var popsIn: Bool {
        get { self[PopsInKey.self] }
        set { self[PopsInKey.self] = newValue }
    }
}

@MainActor
private final class PopInState: ObservableObject {
    @Published var isShown = !Motion.isOn
}

/// A floating capsule appears with a small bounce. It can be used at once: the keyboard does not wait for it.
struct PopIn: ViewModifier {
    @Environment(\.popsIn) private var popsIn
    @StateObject private var state = PopInState()

    private var isShown: Bool { state.isShown || !popsIn }

    func body(content: Content) -> some View {
        content
            .scaleEffect(isShown ? 1 : 0.88, anchor: .top)
            // Never quite invisible: SwiftUI does not give the keyboard to what cannot be seen.
            .opacity(isShown ? 1 : 0.02)
            .onAppear {
                guard !state.isShown else { return }
                // In the next turn: started together, the bounce makes SwiftUI forget who asked for the keyboard.
                Task { @MainActor in
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) { state.isShown = true }
                }
            }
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
    /// A key that goes up, a modifier, or the pointer that moves.
    var onOther: ((NSEvent) -> Void)?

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

    /// Gives the keyboard to the text field. SwiftUI does it later, or never when the window is not key yet
    /// or the capsule is still bouncing: letters would be lost.
    func focusTextField() {
        guard let contentView else { return }
        contentView.layoutSubtreeIfNeeded()
        makeFirstResponder(Self.textField(in: contentView))
        // The field chooses all its text, and the next letter would replace it.
        if let editor = firstResponder as? NSTextView { editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0)) }
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(textField(in:)).first
    }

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
        if [.keyUp, .mouseMoved, .flagsChanged].contains(event.type) { onOther?(event) }
        super.sendEvent(event)
    }
}
