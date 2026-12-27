import AppKit
import ShortcutCore
import SwiftUI

/// Everything needed to run one command of a session.
struct TerminalCommandRequest: Sendable {
    let command: String
    let workingDirectory: String
    let interruption: TerminalCommandInterruption
}

/// One command of the session and what came out of it.
struct TerminalSessionEntry: Equatable {
    enum Outcome: Equatable {
        case finished(TerminalCommandResult)
        case failed(String)
    }

    let folder: String
    let command: String
    /// Missing while the command is running.
    var outcome: Outcome?

    var characterCount: Int {
        switch outcome {
        case .finished(let result): command.utf16.count + result.standardOutput.utf16.count + result.standardError.utf16.count
        case .failed(let message): command.utf16.count + message.utf16.count
        case nil: command.utf16.count
        }
    }
}

enum TerminalCapsuleState: Equatable {
    case input(errorMessage: String?)
    case running
    case interrupting
    case preview

    var isRunning: Bool {
        self == .running || self == .interrupting
    }
}

/// The session as styled text, ready to be measured and shown.
struct TerminalTranscript: Equatable {
    let text: NSAttributedString
    let latestCommandRange: NSRange

    init(entries: [TerminalSessionEntry], metrics: TerminalCapsuleMetrics) {
        let regular = NSFont.monospacedSystemFont(ofSize: metrics.outputFontSize, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: metrics.outputFontSize, weight: .bold)
        let body = NSMutableParagraphStyle()
        body.lineBreakMode = .byCharWrapping
        let nextCommand = NSMutableParagraphStyle()
        nextCommand.lineBreakMode = .byCharWrapping
        nextCommand.paragraphSpacingBefore = metrics.scaled(7)
        let faint = NSColor.white.withAlphaComponent(0.6)
        let warning = NSColor.systemOrange

        let result = NSMutableAttributedString()
        var latest = NSRange(location: 0, length: 0)
        for (index, entry) in entries.enumerated() {
            let paragraph = index == 0 ? body : nextCommand
            func add(_ text: String, _ color: NSColor, font: NSFont = regular, style: NSParagraphStyle = body) {
                result.append(NSAttributedString(
                    string: text,
                    attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style]
                ))
            }
            if index > 0 { add("\n", faint) }
            let start = result.length
            if let folder = Self.shortFolderName(entry.folder) {
                add("\(folder) ", faint, style: paragraph)
            }
            add("› ", Self.promptColor(for: entry.outcome), font: bold, style: paragraph)
            add(entry.command, .white, font: bold, style: paragraph)
            latest = NSRange(location: start, length: result.length - start)

            switch entry.outcome {
            case .finished(let finished):
                let output = Self.withoutTrailingNewlines(finished.standardOutput)
                let error = Self.withoutTrailingNewlines(finished.standardError)
                if !output.isEmpty { add("\n\(output)", .white.withAlphaComponent(0.92)) }
                if !error.isEmpty { add("\n\(error)", warning) }
                if finished.outputWasTruncated { add("\n" + tr("Output troncato: limite 1 MiB per flusso."), faint) }
                if finished.wasInterrupted {
                    add("\n" + tr("Comando interrotto."), warning)
                } else if finished.exitCode != 0 {
                    add("\n" + tr("Terminato con codice \(Int(finished.exitCode))."), warning)
                } else if output.isEmpty && error.isEmpty {
                    add("\n" + tr("Nessun output."), faint)
                }
            case .failed(let message):
                add("\n" + tr("Impossibile avviare il comando: \(message)"), warning)
            case nil:
                break
            }
        }
        text = result
        latestCommandRange = latest
    }

    /// The home folder needs no label; everywhere else its name tells where the command runs.
    static func shortFolderName(_ path: String) -> String? {
        guard path != FileManager.default.homeDirectoryForCurrentUser.path else { return nil }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    private static func promptColor(for outcome: TerminalSessionEntry.Outcome?) -> NSColor {
        switch outcome {
        case .finished(let result) where result.exitCode == 0 && !result.wasInterrupted: .systemGreen
        case .finished, .failed: .systemOrange
        case nil: .white
        }
    }

    private static func withoutTrailingNewlines(_ text: String) -> String {
        guard let last = text.lastIndex(where: { !$0.isNewline }) else { return "" }
        return String(text[...last])
    }
}

/// Every capsule dimension, derived from the size chosen in Settings.
struct TerminalCapsuleMetrics: Equatable {
    /// Transparent border around the capsule, so the window never cuts its shadow.
    static let shadowMargin: CGFloat = 32

    let scale: CGFloat

    var width: CGFloat { scaled(360) }
    var barHeight: CGFloat { scaled(44) }
    var transcriptInsets: CGSize { CGSize(width: scaled(14), height: scaled(10)) }
    var separatorHeight: CGFloat { 1 }
    var outputFontSize: CGFloat { fontSize(11) }
    var maximumTranscriptHeight: CGFloat { scaled(136) }
    var tallestHeight: CGFloat { sessionHeight(transcriptHeight: maximumTranscriptHeight) }

    func scaled(_ value: CGFloat) -> CGFloat {
        CapsuleScale(value: scale)(value)
    }

    func fontSize(_ value: CGFloat) -> CGFloat {
        CapsuleScale(value: scale).font(value)
    }

    /// Without commands the capsule is only the bar; then it grows with the session, up to a limit.
    func size(for transcript: TerminalTranscript?) -> CGSize {
        guard let transcript else { return CGSize(width: width, height: barHeight) }
        // The first characters are enough to know whether the text fills the tallest capsule.
        let measured = transcript.text
            .attributedSubstring(from: NSRange(location: 0, length: min(transcript.text.length, 2_000)))
            .boundingRect(
                with: CGSize(width: width - 2 * transcriptInsets.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
        let height = min(measured.height.rounded(.up) + 2, maximumTranscriptHeight)
        return CGSize(width: width, height: sessionHeight(transcriptHeight: height))
    }

    private func sessionHeight(transcriptHeight: CGFloat) -> CGFloat {
        2 * transcriptInsets.height + transcriptHeight + separatorHeight + barHeight
    }
}

/// Places the capsule next to the pointer, never under it: output stays open while the pointer is on it.
struct TerminalCapsulePlacement {
    private static let pointerDistance: CGFloat = 14
    private static let edgeDistance: CGFloat = 8

    let pointer: CGPoint
    let visibleFrame: CGRect

    /// `tallest` picks the side once, so a capsule that grows into its output does not switch sides.
    func frame(for size: CGSize, tallest: CGFloat) -> CGRect {
        let area = visibleFrame.insetBy(dx: Self.edgeDistance, dy: Self.edgeDistance)
        let spaceBelow = pointer.y - Self.pointerDistance - area.minY
        let spaceAbove = area.maxY - pointer.y - Self.pointerDistance
        let opensBelow = spaceBelow >= tallest || spaceBelow >= spaceAbove
        let y = opensBelow
            ? pointer.y - Self.pointerDistance - size.height
            : pointer.y + Self.pointerDistance
        return CGRect(
            x: min(max(pointer.x - size.width / 2, area.minX), max(area.minX, area.maxX - size.width)),
            y: min(max(y, area.minY), max(area.minY, area.maxY - size.height)),
            width: size.width,
            height: size.height
        )
    }
}

/// The commands of every session since the app is open, to call them back with the arrows. They are never written on
/// the disk: a command can contain a password.
@MainActor
final class TerminalHistory {
    private static let most = 200
    /// The last one is at the end.
    private(set) var commands: [String] = []

    nonisolated init() {}

    func add(_ command: String) {
        let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard commands.last != command else { return }
        commands = (commands + [command]).suffix(Self.most)
    }
}

/// A terminal session: commands run one after the other and share the folder they leave behind.
@MainActor
final class TerminalCommandCapsuleModel: ObservableObject {
    // shortcut: keep the last 50 commands and about 2 million characters; raise only if longer sessions are needed.
    private static let maximumEntries = 50
    private static let maximumCharacters = 2_100_000

    @Published var command: String {
        didSet {
            if case .input(let errorMessage) = state, errorMessage != nil {
                state = .input(errorMessage: nil)
            }
        }
    }
    @Published private(set) var state: TerminalCapsuleState
    @Published private(set) var transcript: TerminalTranscript?
    @Published var metrics: TerminalCapsuleMetrics {
        didSet { updateTranscript() }
    }
    private(set) var entries: [TerminalSessionEntry] = []
    private(set) var workingDirectory = FileManager.default.homeDirectoryForCurrentUser.path
    var onSizeChange: @MainActor () -> Void = {}
    var onExit: @MainActor () -> Void = {}

    private let history: TerminalHistory
    /// The place in the history of the command in the field. Nil while the user writes a new one.
    private var recalled: Int?
    /// What the user was writing before going back in the history.
    private var draft = ""
    private let onSubmit: @MainActor (TerminalCommandRequest) -> Void
    private var interruption: TerminalCommandInterruption?

    init(
        initialCommand: String,
        metrics: TerminalCapsuleMetrics = TerminalCapsuleMetrics(scale: 1),
        history: TerminalHistory = TerminalHistory(),
        onSubmit: @escaping @MainActor (TerminalCommandRequest) -> Void
    ) {
        command = initialCommand
        state = .input(errorMessage: nil)
        self.metrics = metrics
        self.history = history
        self.onSubmit = onSubmit
    }

    var size: CGSize { metrics.size(for: transcript) }

    func submit() {
        guard case .input = state else { return }
        let submitted = command
        command = ""
        recalled = nil
        switch submitted.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "":
            // The error takes the place of the placeholder, which only shows in an empty field.
            state = .input(errorMessage: tr("Prima scrivi un comando"))
        case "clear":
            entries = []
            updateTranscript()
        case "exit":
            onExit()
        default:
            history.add(submitted)
            let interruption = TerminalCommandInterruption()
            self.interruption = interruption
            entries.append(TerminalSessionEntry(folder: workingDirectory, command: submitted))
            state = .running
            updateTranscript()
            onSubmit(TerminalCommandRequest(
                command: submitted,
                workingDirectory: workingDirectory,
                interruption: interruption
            ))
        }
    }

    /// Writes in the field the command before (-1) or after (1), and at the end what the user was writing.
    /// False when there is no field to write in.
    func recall(by step: Int) -> Bool {
        guard case .input = state else { return false }
        let commands = history.commands
        let place = recalled ?? commands.count
        let next = min(max(place + step, 0), commands.count)
        guard next != place else { return true }
        if recalled == nil { draft = command }
        recalled = next == commands.count ? nil : next
        command = recalled.map { commands[$0] } ?? draft
        return true
    }

    func interrupt() {
        guard state == .running else { return }
        state = .interrupting
        interruption?.interrupt()
    }

    func finish(with outcome: TerminalSessionEntry.Outcome) {
        guard state.isRunning, !entries.isEmpty else { return }
        entries[entries.count - 1].outcome = outcome
        if case .finished(let result) = outcome { workingDirectory = result.workingDirectory }
        interruption = nil
        state = .input(errorMessage: nil)
        updateTranscript()
    }

    func showPreview() {
        state = .preview
    }

    private func updateTranscript() {
        var characters = entries.reduce(0) { $0 + $1.characterCount }
        while entries.count > 1, entries.count > Self.maximumEntries || characters > Self.maximumCharacters {
            characters -= entries.removeFirst().characterCount
        }
        transcript = entries.isEmpty ? nil : TerminalTranscript(entries: entries, metrics: metrics)
        onSizeChange()
    }
}

@MainActor
final class TerminalCommandCapsuleCoordinator {
    private let scale: @MainActor () -> CGFloat
    private let pointerLocation: @MainActor () -> CGPoint
    private let outputDuration: Duration
    private let previewDuration: Duration
    private let history = TerminalHistory()
    /// Lives while the capsule is open or its command is still running.
    private var model: TerminalCommandCapsuleModel?
    private var window: FloatingCapsulePanel?
    private var placement: TerminalCapsulePlacement?
    private var dismissalTask: Task<Void, Never>?

    init(
        scale: @escaping @MainActor () -> CGFloat = { CapsuleSizePreference.value(from: .standard) },
        pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation },
        outputDuration: Duration = .seconds(8),
        previewDuration: Duration = .seconds(2)
    ) {
        self.scale = scale
        self.pointerLocation = pointerLocation
        self.outputDuration = outputDuration
        self.previewDuration = previewDuration
    }

    /// Opens a session, or returns to the one that is open or still running.
    func prompt(
        initialCommand: String,
        onSubmit: @escaping @MainActor (TerminalCommandRequest) -> Void
    ) {
        if let model, model.state != .preview {
            if let window {
                window.makeKeyAndOrderFront(nil)
            } else {
                present(model, takesKeyboard: true)
            }
            return
        }
        dismissCurrent()
        let model = TerminalCommandCapsuleModel(initialCommand: initialCommand, history: history, onSubmit: onSubmit)
        model.onSizeChange = { [weak self] in self?.resizePanel() }
        model.onExit = { [weak self] in self?.dismissCurrent() }
        present(model, takesKeyboard: true)
    }

    func show(_ result: TerminalCommandResult) {
        finish(with: .finished(result))
    }

    func showFailure(_ message: String) {
        finish(with: .failed(message))
    }

    /// Applies the size chosen in Settings to the visible capsule, or shows a short preview of it.
    func previewSize() {
        if let model, window != nil {
            model.metrics = currentMetrics
            resizePanel()
        } else if model == nil {
            let model = TerminalCommandCapsuleModel(initialCommand: "", onSubmit: { _ in })
            model.showPreview()
            present(model, takesKeyboard: false)
            // The preview opens over Settings, so clicks must keep reaching the slider below it.
            window?.ignoresMouseEvents = true
        }
        if model?.state == .preview { scheduleDismissal(after: previewDuration) }
    }

    /// Closes the capsule. A running command goes on, and its session comes back with the result.
    func dismissCurrent() {
        cancelDismissal()
        window?.orderOut(nil)
        // The session outlives its window: a closed one still in memory would compete for the cursor.
        window?.contentView = nil
        window?.close()
        window = nil
        placement = nil
        if model?.state.isRunning != true { model = nil }
    }

    private func finish(with outcome: TerminalSessionEntry.Outcome) {
        guard let model, model.state.isRunning else { return }
        model.finish(with: outcome)
        guard window == nil else { return }
        // The user closed the capsule: show the result without taking the keyboard, then leave.
        present(model, takesKeyboard: false)
        scheduleDismissal(after: outputDuration)
    }

    private var currentMetrics: TerminalCapsuleMetrics {
        TerminalCapsuleMetrics(scale: scale())
    }

    private func present(_ model: TerminalCommandCapsuleModel, takesKeyboard: Bool) {
        self.model = model
        model.metrics = currentMetrics
        let placement = placementAtPointer()
        self.placement = placement
        let panel = FloatingCapsulePanel(contentRect: panelFrame(for: model, at: placement))
        panel.onKeyDown = { [weak self, weak panel] event in
            switch event.keyCode {
            case 53:
                self?.dismissCurrent()
                return true
            case 125, 126:
                // Only while writing: in the text of the session the arrows move the selection.
                guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                      let field = panel?.firstResponder as? NSTextView, field.isFieldEditor,
                      model.recall(by: event.keyCode == 126 ? -1 : 1) else { return false }
                // Written here as if it were typed: SwiftUI would do it later, and Return could run something else.
                field.insertText(model.command, replacementRange: NSRange(location: 0, length: field.string.utf16.count))
                return true
            default:
                return false
            }
        }
        // Clicking a result that would close by itself continues its session.
        panel.onBecomeKey = { [weak self] in self?.cancelDismissal() }
        let hostingView = FloatingCapsuleHostingView(
            rootView: TerminalCommandCapsuleView(model: model) { [weak self] in
                self?.dismissCurrent()
            }
        )
        // The coordinator owns the window size; SwiftUI must not resize it from another corner.
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        window = panel
        if takesKeyboard {
            panel.makeKeyAndOrderFront(nil)
            panel.focusTextField()
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// Resizes around the place where the capsule opened, even if the pointer has moved since.
    private func resizePanel() {
        guard let window, let model, let placement else { return }
        window.setFrame(panelFrame(for: model, at: placement), display: true)
    }

    private func placementAtPointer() -> TerminalCapsulePlacement {
        let pointer = pointerLocation()
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        return TerminalCapsulePlacement(pointer: pointer, visibleFrame: screen?.visibleFrame ?? .zero)
    }

    private func panelFrame(
        for model: TerminalCommandCapsuleModel,
        at placement: TerminalCapsulePlacement
    ) -> CGRect {
        placement
            .frame(for: model.size, tallest: model.metrics.tallestHeight)
            .insetBy(dx: -TerminalCapsuleMetrics.shadowMargin, dy: -TerminalCapsuleMetrics.shadowMargin)
    }

    private var pointerIsOverCapsule: Bool {
        guard let window, model?.state != .preview else { return false }
        return window.frame
            .insetBy(dx: TerminalCapsuleMetrics.shadowMargin, dy: TerminalCapsuleMetrics.shadowMargin)
            .contains(pointerLocation())
    }

    private func scheduleDismissal(after duration: Duration) {
        dismissalTask?.cancel()
        dismissalTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            // Do not close output that is being read, scrolled, or selected.
            while !Task.isCancelled, self?.pointerIsOverCapsule == true {
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            self?.dismissCurrent()
        }
    }

    private func cancelDismissal() {
        dismissalTask?.cancel()
        dismissalTask = nil
    }
}

private struct TerminalCommandCapsuleView: View {
    @ObservedObject var model: TerminalCommandCapsuleModel
    let dismiss: () -> Void
    @FocusState private var inputFocused: Bool
    @AppStorage(AppLook.key) private var look = AppLook.initial

    private var metrics: TerminalCapsuleMetrics { model.metrics }

    var body: some View {
        let size = model.size
        VStack(spacing: 0) {
            if let transcript = model.transcript {
                TerminalTranscriptView(transcript: transcript)
                    .padding(.horizontal, metrics.transcriptInsets.width)
                    .padding(.vertical, metrics.transcriptInsets.height)
                    .frame(maxHeight: .infinity)
                Rectangle()
                    .fill(.white.opacity(0.14))
                    .frame(height: metrics.separatorHeight)
            }
            bar.frame(height: metrics.barHeight)
        }
        .frame(width: size.width, height: size.height)
        .modifier(FloatingCapsuleSurface(shape: shape, isFocused: inputFocused))
        .modifier(PopIn())
        .padding(TerminalCapsuleMetrics.shadowMargin)
    }

    @ViewBuilder
    private var bar: some View {
        switch model.state {
        case .input(let errorMessage):
            inputBar(errorMessage: errorMessage)
                .onAppear { inputFocused = true }
        case .preview:
            inputBar(errorMessage: nil)
                .allowsHitTesting(false)
        case .running:
            runningBar(isInterrupting: false)
        case .interrupting:
            runningBar(isInterrupting: true)
        }
    }

    private var shape: RoundedRectangle {
        if model.transcript == nil {
            // Continuous corners leave a stray vertical line at each end when the radius is half the height.
            RoundedRectangle(cornerRadius: metrics.barHeight / 2, style: .circular)
        } else {
            RoundedRectangle(cornerRadius: metrics.barHeight / 2, style: .continuous)
        }
    }

    private var placeholder: String {
        TerminalTranscript.shortFolderName(model.workingDirectory).map { tr("Comando in \($0)…") }
            ?? tr("Scrivi un comando…")
    }

    private func inputBar(errorMessage: String?) -> some View {
        HStack(spacing: metrics.scaled(8)) {
            terminalIcon

            TextField(
                tr("Comando Terminale"),
                text: $model.command,
                prompt: Text(errorMessage ?? placeholder)
                    .foregroundStyle(errorMessage == nil ? Color.white.opacity(0.55) : Color.orange)
            )
            .textFieldStyle(.plain)
            .font(.system(size: metrics.fontSize(14), weight: .medium, design: .monospaced))
            .foregroundStyle(.white)
            .tint(.white)
            .focused($inputFocused)
            .accessibilityLabel(tr("Comando Terminale"))
            .onSubmit(model.submit)

            closeButton

            Button(action: model.submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: metrics.fontSize(12), weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.9))
                    .frame(width: metrics.scaled(28), height: metrics.scaled(28))
                    .background(.white, in: Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .help(tr("Esegui (Invio)"))
            .accessibilityLabel(tr("Esegui comando"))
        }
        .padding(.horizontal, metrics.scaled(8))
    }

    private func runningBar(isInterrupting: Bool) -> some View {
        HStack(spacing: metrics.scaled(8)) {
            terminalIcon
            Text(isInterrupting ? tr("Interruzione in corso…") : tr("Esecuzione comando…"))
                .font(.system(size: metrics.fontSize(13), weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 0)
            if !isInterrupting {
                Button(action: model.interrupt) {
                    Label(tr("Interrompi"), systemImage: "stop.fill")
                        .font(.system(size: metrics.fontSize(11), weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, metrics.scaled(10))
                        .frame(height: metrics.scaled(26))
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(".", modifiers: .command)
                .help(tr("Interrompi il comando ⌘."))
                .accessibilityLabel(tr("Interrompi comando"))
            }
            closeButton
        }
        .padding(.horizontal, metrics.scaled(8))
    }

    private var terminalIcon: some View {
        Image(systemName: "terminal.fill")
            .font(.system(size: metrics.fontSize(12), weight: .semibold))
            .foregroundStyle(look == .dark ? .white.opacity(0.9) : CapsuleStyle.onWhite)
            .frame(width: metrics.scaled(28), height: metrics.scaled(28))
            .background(look == .dark ? .white.opacity(0.1) : CapsuleColor.leaf.color, in: Circle())
            .accessibilityHidden(true)
    }

    private var closeButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .font(.system(size: metrics.fontSize(10), weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
                .frame(width: metrics.scaled(24), height: metrics.scaled(24))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tr("Chiudi (Esc)"))
        .accessibilityLabel(tr("Chiudi capsula"))
    }
}

private struct TerminalTranscriptView: NSViewRepresentable {
    let transcript: TerminalTranscript

    func makeNSView(context: Context) -> TerminalTranscriptScrollView {
        let view = TerminalTranscriptScrollView()
        view.show(transcript)
        return view
    }

    func updateNSView(_ view: TerminalTranscriptScrollView, context: Context) {
        view.show(transcript)
    }
}

/// Selectable session text that keeps the latest command in view.
final class TerminalTranscriptScrollView: NSScrollView {
    let textView = NSTextView(frame: .zero)
    private var transcript: TerminalTranscript?
    private var needsReveal = false

    init() {
        super.init(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        // Copies plain text: white text would be unreadable when pasted in a document.
        textView.isRichText = false
        textView.drawsBackground = false
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel(tr("Storico della sessione"))
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = false
        autohidesScrollers = true
        documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ transcript: TerminalTranscript) {
        guard transcript != self.transcript else { return }
        self.transcript = transcript
        textView.textStorage?.setAttributedString(transcript.text)
        needsReveal = true
        needsLayout = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { needsReveal = true }
        super.setFrameSize(newSize)
    }

    override func layout() {
        super.layout()
        guard needsReveal, let transcript, bounds.height > 0 else { return }
        needsReveal = false
        // Show the end, then go back just enough to see the command the output belongs to.
        textView.scrollRangeToVisible(NSRange(location: transcript.text.length, length: 0))
        textView.scrollRangeToVisible(transcript.latestCommandRange)
    }
}
