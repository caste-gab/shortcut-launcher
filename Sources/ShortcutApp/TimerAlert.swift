import AppKit
import ShortcutCore
import SwiftUI

/// The timers that have ended and wait for the user.
@MainActor
final class TimerAlertModel: ObservableObject {
    static let width: CGFloat = 380
    static let rowHeight: CGFloat = 48

    @Published fileprivate(set) var ended: [RunningTimer] = []
    /// Grows at every ring: the capsule shakes with it.
    @Published fileprivate(set) var rings = 0
    let scale: CapsuleScale

    init(scale: CapsuleScale) {
        self.scale = scale
    }

    var size: CGSize {
        CGSize(width: scale(Self.width), height: scale(Self.rowHeight) * CGFloat(max(ended.count, 1)))
    }
}

/// Rings and shows a capsule at the top of the screen, which stays until the user answers. It does not take
/// the keyboard: what the user is typing must not stop a timer.
@MainActor
final class TimerAlertCoordinator {
    /// For who left the desk. The capsule stays.
    private static let ringingTime: TimeInterval = 60
    private static let edgeDistance: CGFloat = 12

    private let size: @MainActor () -> CGFloat
    private let sound: @MainActor () -> String
    private let play: @MainActor (String) -> Void
    private let startAgain: @MainActor (RunningTimer) -> Void
    private var model: TimerAlertModel?
    private var window: FloatingCapsulePanel?
    private var bell: Timer?

    init(
        size: @escaping @MainActor () -> CGFloat = { CapsuleSizePreference.value(from: .standard) },
        sound: @escaping @MainActor () -> String = { TimerSound.value(from: .standard) },
        play: @escaping @MainActor (String) -> Void = TimerSound.play,
        startAgain: @escaping @MainActor (RunningTimer) -> Void
    ) {
        self.size = size
        self.sound = sound
        self.play = play
        self.startAgain = startAgain
    }

    func show(_ timers: [RunningTimer]) {
        let model = model ?? TimerAlertModel(scale: CapsuleScale(value: size()))
        self.model = model
        model.ended += timers
        if window == nil {
            let panel = FloatingCapsulePanel(contentRect: .zero)
            // Above the introduction too, if it is open.
            panel.level = .statusBar
            let hostingView = FloatingCapsuleHostingView(rootView: TimerAlertView(
                model: model,
                stop: { [weak self] in self?.stop($0) },
                startAgain: { [weak self] timer in
                    self?.stop(timer)
                    self?.startAgain(timer)
                }
            ))
            hostingView.sizingOptions = []
            panel.contentView = hostingView
            window = panel
        }
        place()
        window?.orderFrontRegardless()
        ring()
        for timer in timers {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
                .announcement: "\(timer.title): \(timer.note == nil ? tr("Tempo scaduto") : tr("Promemoria"))",
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
        }
    }

    private func stop(_ timer: RunningTimer) {
        guard let model else { return }
        model.ended.removeAll { $0.id == timer.id }
        guard model.ended.isEmpty else {
            place()
            return
        }
        bell?.invalidate()
        bell = nil
        window?.orderOut(nil)
        window = nil
        self.model = nil
    }

    /// At the top of the screen in use, where a notification would be.
    private func place() {
        guard let window, let model else { return }
        let pointer = NSEvent.mouseLocation
        let screen = window.isVisible ? window.screen : NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) }
        let area = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let margin = TerminalCapsuleMetrics.shadowMargin
        window.setFrame(CGRect(
            x: area.midX - model.size.width / 2, y: area.maxY - Self.edgeDistance - model.size.height,
            width: model.size.width, height: model.size.height
        ).insetBy(dx: -margin, dy: -margin), display: true)
    }

    private func ring() {
        bell?.invalidate()
        let sound = sound()
        let interval = TimerSound.interval(for: sound)
        var left = Int(Self.ringingTime / interval) - 1
        play(sound)
        model?.rings += 1
        let bell = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.play(sound)
                self?.model?.rings += 1
                left -= 1
                if left <= 0 { self?.bell?.invalidate() }
            }
        }
        RunLoop.main.add(bell, forMode: .common)
        self.bell = bell
    }
}

struct TimerAlertView: View {
    @ObservedObject var model: TimerAlertModel
    let stop: (RunningTimer) -> Void
    let startAgain: (RunningTimer) -> Void

    private var scale: CapsuleScale { model.scale }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.ended) { timer in
                HStack(spacing: scale(10)) {
                    CapsuleChip(systemImage: timer.note == nil ? "timer" : "bell.fill", color: .coral)
                    CapsuleLabel(title: timer.title, detail: detail(of: timer))
                    if timer.note == nil {
                        Button(tr("Ricomincia")) { startAgain(timer) }
                            .buttonStyle(CapsuleButtonStyle())
                            .help(tr("Riavvia \(TimerRequest.written(timer.duration))"))
                    } else {
                        Button(tr("Tra 10 min")) { startAgain(timer) }
                            .buttonStyle(CapsuleButtonStyle())
                            .help(tr("Ricordamelo di nuovo tra 10 minuti"))
                    }
                    Button(tr("Ferma")) { stop(timer) }
                        .buttonStyle(CapsuleButtonStyle(kind: .primary))
                }
                .padding(.horizontal, scale(10))
                .frame(height: scale(TimerAlertModel.rowHeight))
            }
        }
        .frame(width: model.size.width, height: model.size.height)
        .modifier(FloatingCapsuleSurface(
            shape: RoundedRectangle(cornerRadius: scale(TimerAlertModel.rowHeight) / 2, style: .circular), isFocused: true
        ))
        .environment(\.capsuleScale, scale)
        .keyframeAnimator(initialValue: 0.0, trigger: Motion.isOn ? model.rings : 0) { capsule, angle in
            capsule.rotationEffect(.degrees(angle))
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.3, duration: 0.07)
                CubicKeyframe(-1.3, duration: 0.11)
                CubicKeyframe(0.9, duration: 0.11)
                CubicKeyframe(-0.5, duration: 0.1)
                CubicKeyframe(0, duration: 0.1)
            }
        }
        .modifier(PopIn())
        .padding(TerminalCapsuleMetrics.shadowMargin)
    }

    /// One that ended while the app was closed says when.
    private func detail(of timer: RunningTimer) -> String {
        guard timer.note == nil else { return "\(tr("Promemoria")) · \(shortDate(timer.end))" }
        guard Date().timeIntervalSince(timer.end) > 60 else {
            return "\(tr("Tempo scaduto")) · \(TimerRequest.written(timer.duration))"
        }
        let time = timer.end.formatted(.dateTime.hour().minute().locale(Locale(identifier: currentLanguageCode())))
        return tr("Scaduto alle \(time)")
    }
}
