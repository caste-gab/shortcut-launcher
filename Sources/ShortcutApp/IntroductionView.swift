import SceneKit
import ShortcutCore
import SwiftUI

/// Everything that will appear, drawn once before its time: the first one takes longer, and the keys in the air would stop.
struct IntroductionRehearsal: View {
    let introduction: Introduction
    let models: [WebSearchModel]

    var body: some View {
        ZStack {
            ForEach(models.indices, id: \.self) { WebSearchView(model: models[$0], open: { _ in }) }
            VStack {
                ForEach(introduction.ready) { ReadyTile(introduction: introduction, recorder: introduction.recorder, ready: $0) }
                RisingTitle(text: tr("Scegli i tuoi tasti."), size: introduction.layout.unit * 0.62)
            }
        }
        .environment(\.capsuleScale, introduction.layout.scale)
        .environment(\.colorScheme, .dark)
    }

    /// To put in the window for a moment, where nobody notices it.
    @MainActor
    static func view(for introduction: Introduction) -> NSView {
        let view = NSHostingView(rootView: IntroductionRehearsal(introduction: introduction, models: introduction.rehearsal()))
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: introduction.layout.size)
        // What cannot be seen at all is not drawn.
        view.alphaValue = 0.01
        return view
    }
}

/// What is written and what can be clicked over the desk of the keys.
struct IntroductionView: View {
    @ObservedObject var introduction: Introduction
    @ObservedObject private var recorder: HotKeyRecorder

    private var layout: IntroductionLayout { introduction.layout }
    private var unit: CGFloat { layout.unit }

    init(introduction: Introduction) {
        self.introduction = introduction
        recorder = introduction.recorder
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            words
            if introduction.stage == .press { largeKeys }
            // Ready before it is seen: when the keys become it there is no time.
            if [.press, .opening, .examples, .turn].contains(introduction.stage) { capsule }
            if introduction.stage == .choice { choices }
            corner
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .environment(\.capsuleScale, layout.scale)
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .animation(Motion.isOn ? nil : .easeOut(duration: 0.3), value: introduction.stage)
    }

    private var words: some View {
        ZStack(alignment: .top) {
            if !introduction.title.isEmpty {
                VStack(spacing: unit * 0.09) {
                    RisingTitle(text: introduction.title, size: unit * 0.62)
                    Text(introduction.detail)
                        .font(.system(size: max(13, unit * 0.2), weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .id(introduction.title)
                .transition(.opacity)
            }
        }
        .frame(width: layout.words.width, height: layout.words.height, alignment: .top)
        .animation(Motion.isOn ? .easeOut(duration: 0.22) : nil, value: introduction.title)
        // Their copy flies away.
        .opacity(introduction.isSilent ? 0 : 1)
        .animation(Motion.isOn ? nil : .easeOut(duration: 0.3), value: introduction.isSilent)
        .offset(x: layout.words.minX, y: layout.words.minY)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .onChange(of: introduction.title) { _, title in
            AccessibilityNotification.Announcement("\(title) \(introduction.detail)").post()
        }
    }

    /// The two keys are drawn on the desk: here they only take the clicks.
    private var largeKeys: some View {
        Button(action: introduction.click) {
            Color.clear.contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(introduction.hotKey.displayText)
        .frame(width: 10.4 * unit, height: 2.5 * unit)
        .position(layout.point(0.1, -0.1))
    }

    private var capsule: some View {
        WebSearchView(
            model: introduction.search,
            places: CapsulePlaces(normal: CGPoint(
                x: layout.field.minX - TerminalCapsuleMetrics.shadowMargin, y: layout.field.minY - TerminalCapsuleMetrics.shadowMargin
            )),
            open: { _ in introduction.goOn() }
        )
        .environment(\.popsIn, false)
        .opacity(introduction.isCapsuleShown ? 1 : 0)
        .animation(.easeOut(duration: 0.14), value: introduction.isCapsuleShown)
        .allowsHitTesting(introduction.isCapsuleShown)
        .accessibilityHidden(introduction.stage != .turn)
    }

    private var choices: some View {
        ForEach(0..<6) { index in
            Group {
                if introduction.ready.indices.contains(index) {
                    ReadyTile(introduction: introduction, recorder: recorder, ready: introduction.ready[index])
                } else if index == 4 {
                    loginTile
                } else {
                    createButton
                }
            }
            .frame(width: layout.tiles[index].width, height: layout.tiles[index].height)
            .modifier(FromCapsule(
                index: index,
                start: CGSize(width: layout.field.midX - layout.tiles[index].midX, height: layout.field.midY - layout.tiles[index].midY)
            ))
            .offset(x: layout.tiles[index].minX, y: layout.tiles[index].minY)
        }
        .overlay(alignment: .topLeading) {
            if let problem = introduction.problem ?? sharedProblem {
                Text(problem)
                    .font(.system(size: max(12, unit * 0.16), weight: .medium))
                    .foregroundStyle(CapsuleColor.sun.color)
                    .shadow(color: .black, radius: 6)
                    .multilineTextAlignment(.center)
                    .frame(width: layout.words.width)
                    .offset(x: layout.words.minX, y: (layout.tiles.last?.maxY ?? 0) + unit * 0.06)
                    .onAppear { AccessibilityNotification.Announcement(problem).post() }
            }
        }
    }

    private var sharedProblem: String? {
        guard introduction.isShared, introduction.stage == .choice else { return nil }
        return tr("Con \(introduction.hotKey.displayText) si è aperta anche un’altra app: clicca i tasti qui sopra per cambiarli.")
    }

    private var loginTile: some View {
        Toggle(isOn: $introduction.startsAtLogin) {
            HStack(spacing: layout.scale(10)) {
                TileIcon(systemImage: "power", color: .sun, isLit: introduction.startsAtLogin)
                CapsuleLabel(title: tr("Avvia al login"), detail: tr("Così i tasti funzionano sempre."))
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .modifier(TileSurface(isLit: introduction.startsAtLogin))
    }

    private var createButton: some View {
        Button(action: introduction.goOn) {
            HStack(spacing: layout.scale(10)) {
                Text(createTitle)
                Text("↩").opacity(0.55)
            }
            .font(.system(size: layout.scale.font(14), weight: .bold))
            .foregroundStyle(CapsuleStyle.onWhite)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressedDown())
        .contentShape(.focusEffect, Capsule())
    }

    private var createTitle: String {
        switch introduction.newCount {
        case 0: tr("Comincia")
        case 1: tr("Crea 1 shortcut")
        default: tr("Crea \(introduction.newCount) shortcut")
        }
    }

    private var corner: some View {
        HStack(spacing: layout.scale(8)) {
            if introduction.stage == .examples || introduction.stage == .turn {
                Button(tr("Avanti"), action: introduction.goOn)
                    .buttonStyle(CapsuleButtonStyle(kind: introduction.stage == .turn ? .primary : .secondary))
                    .transition(.opacity)
            }
            if introduction.stage != .leaving {
                Button { introduction.hasMusic.toggle() } label: {
                    Image(systemName: introduction.hasMusic ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .buttonStyle(CapsuleButtonStyle(isRound: true))
                .help(introduction.hasMusic ? tr("Spegni la musica") : tr("Accendi la musica"))
                .accessibilityLabel(introduction.hasMusic ? tr("Spegni la musica") : tr("Accendi la musica"))
                Button(action: introduction.skip) {
                    HStack(spacing: layout.scale(6)) {
                        Text(introduction.stage == .choice ? tr("Non ora") : tr("Salta"))
                        Text("esc").opacity(0.6)
                    }
                }
                .buttonStyle(CapsuleButtonStyle())
            }
        }
        .frame(width: layout.corner.width, height: layout.corner.height, alignment: .trailing)
        .offset(x: layout.corner.minX, y: layout.corner.minY)
        .animation(Motion.isOn ? .easeOut(duration: 0.2) : nil, value: introduction.stage)
    }
}

@MainActor
private final class Appearance: ObservableObject {
    @Published var isShown = !Motion.isOn
}

/// The words come up one after the other from behind a line.
private struct RisingTitle: View {
    let text: String
    let size: CGFloat
    @StateObject private var appearance = Appearance()

    var body: some View {
        HStack(spacing: size * 0.26) {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { index, word in
                Text(word)
                    .font(Font(NSFont.introduction(size: size)))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(y: appearance.isShown ? 0 : size * 1.15)
                    .animation(.spring(response: 0.5, dampingFraction: 0.68).delay(Double(index) * 0.07), value: appearance.isShown)
                    // A little higher and lower than the words, for their accents and tails.
                    .padding(.vertical, size * 0.06)
                    .clipped()
                    .padding(.vertical, -size * 0.06)
            }
        }
        .frame(height: size * 1.2)
        .accessibilityElement()
        .accessibilityLabel(text)
        .onAppear {
            guard !appearance.isShown else { return }
            Task { @MainActor in appearance.isShown = true }
        }
    }
}

/// A shortcut to choose, with its keys and a switch. A click anywhere turns it on or off.
private struct ReadyTile: View {
    let introduction: Introduction
    @ObservedObject var recorder: HotKeyRecorder
    let ready: ReadyShortcut
    @Environment(\.capsuleScale) private var scale
    @StateObject private var hover = CapsuleHover()

    private var isRecording: Bool { recorder.isRecording && introduction.recording == ready.choice }

    var body: some View {
        HStack(spacing: scale(10)) {
            Button { introduction.toggle(ready.choice) } label: {
                HStack(spacing: scale(10)) {
                    TileIcon(systemImage: ready.choice.systemImage, color: ready.choice.color, isLit: ready.isOn)
                    CapsuleLabel(title: ready.choice.title, detail: explanation)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            if ready.isMine {
                CapsuleKeys(text: ready.hotKey.displayText)
                Image(systemName: "checkmark")
                    .font(.system(size: scale.font(12), weight: .bold))
                    .foregroundStyle(ready.choice.color.color)
                    .frame(width: scale(28))
                    .accessibilityLabel(tr("È già tra le tue shortcut"))
            } else {
                Button(isRecording ? recorder.title : ready.hotKey.displayText) { introduction.record(ready.choice) }
                    .buttonStyle(CapsuleButtonStyle(kind: isRecording ? .primary : .secondary))
                    .help(isRecording ? tr("Esc per annullare") : tr("Cambia la combinazione di tasti"))
                    .accessibilityLabel(isRecording ? tr("Premi la combinazione") : "\(ready.choice.title) \(ready.hotKey.displayText)")
                Toggle(ready.choice.title, isOn: Binding(get: { ready.isOn }, set: { _ in introduction.toggle(ready.choice) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(.green)
            }
        }
        .modifier(TileSurface(isLit: ready.isOn, isHovered: hover.isInside))
        .onHover { hover.isInside = $0 }
    }

    private var explanation: String {
        switch ready.choice {
        case .webSearch: tr("App, conti e timer")
        case .browser: tr("Quello che usi di solito")
        case .terminalCommand: tr("Senza aprire il Terminale")
        case .convertFile: tr("Immagini, video, audio")
        default: ""
        }
    }
}

/// Lit with the color that the keys have on the desk.
private struct TileIcon: View {
    @Environment(\.capsuleScale) private var scale
    let systemImage: String
    let color: CapsuleColor
    let isLit: Bool

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: scale.font(12), weight: .semibold))
            .foregroundStyle(isLit ? CapsuleStyle.onWhite : .white.opacity(0.9))
            .frame(width: scale(CapsuleStyle.controlSize), height: scale(CapsuleStyle.controlSize))
            .background(isLit ? color.color : .white.opacity(0.14), in: Circle())
            .animation(.easeOut(duration: 0.15), value: isLit)
            .accessibilityHidden(true)
    }
}

private struct TileSurface: ViewModifier {
    @Environment(\.capsuleScale) private var scale
    let isLit: Bool
    var isHovered = false

    // Continuous corners leave a stray vertical line at each end when the radius is half the height.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: scale(48) / 2, style: .circular) }

    func body(content: Content) -> some View {
        content
            .padding(.leading, scale(10))
            .padding(.trailing, scale(14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Not the glass of the other capsules: what is behind is already out of focus, and these have to fly.
            .background(Color(white: 0.02).opacity(0.86), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(isLit || isHovered ? 0.46 : 0.22), lineWidth: 1))
    }
}

/// The capsule splits into the choices, which are as large as it is. Only their place changes: SwiftUI draws again
/// what changes its size, and it would be too slow.
private struct FromCapsule: ViewModifier {
    let index: Int
    /// Where the capsule is, from here.
    let start: CGSize
    @StateObject private var appearance = Appearance()

    func body(content: Content) -> some View {
        content
            .offset(appearance.isShown ? .zero : start)
            .animation(.spring(response: 0.52, dampingFraction: 0.7).delay(Double(index) * 0.045), value: appearance.isShown)
            // The first one covers the others until they move.
            .zIndex(-Double(index))
            .onAppear {
                guard !appearance.isShown else { return }
                Task { @MainActor in appearance.isShown = true }
            }
    }
}

private struct PressedDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
