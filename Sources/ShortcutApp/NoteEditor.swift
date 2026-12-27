import AppKit
import ShortcutCore
import SwiftUI

/// A note being written. It is saved a moment after each change, and when the user leaves it.
@MainActor
final class NoteEditorModel: ObservableObject {
    enum State {
        case saved, changed, failed
        /// The user wants to leave a note that cannot be saved: the next time it is left as it is.
        case leaving
        case notExported
    }

    @Published private(set) var state = State.saved
    @Published var text: String {
        didSet { if text != oldValue { textChanged() } }
    }
    private(set) var note: QuickNote
    let notes: NoteBook
    private let delay: Duration
    private var saving: Task<Void, Never>?

    init(note: QuickNote, notes: NoteBook, delay: Duration = .milliseconds(600)) {
        self.note = note
        self.notes = notes
        self.delay = delay
        text = note.text
    }

    var title: String { QuickNote(name: note.name, text: text, date: note.date).title }

    private func textChanged() {
        saving?.cancel()
        guard text != note.text else { return state = .saved }
        state = .changed
        saving = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// False when the text did not reach the disk.
    @discardableResult
    func save() -> Bool {
        saving?.cancel()
        // The file keeps the last words until the note is left without any.
        guard text != note.text, !text.allSatisfy(\.isWhitespace) else { return true }
        guard let saved = notes.save(text, as: note) else {
            state = .failed
            return false
        }
        note = saved
        state = .saved
        return true
    }

    func showExportProblem() {
        state = .notExported
    }

    /// Saves, and removes a note left without words. False when it cannot be saved, the first time.
    func leave() -> Bool {
        if state == .leaving { return true }
        guard save() else {
            state = .leaving
            return false
        }
        if text.allSatisfy(\.isWhitespace) { _ = notes.remove(note) }
        return true
    }

    /// Another app may have changed the note while the user was elsewhere.
    func readAgain() {
        guard text == note.text, let current = notes.current(note), current.text != note.text else { return }
        note = current
        text = current.text
    }
}

private struct MarkdownEditor: NSViewRepresentable {
    @ObservedObject var model: NoteEditorModel
    let look: MarkdownLook

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let text = MarkdownTextView()
        text.pictures = model.notes
        text.delegate = context.coordinator
        text.setAccessibilityLabel(tr("Testo dell’appunto"))
        text.textContainerInset = CGSize(width: look.scale(18), height: look.scale(8))
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: look.scale(12), right: 0)
        scroll.documentView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? MarkdownTextView else { return }
        text.look = look
        // What the user writes is already there, and writing it again would move the cursor.
        if text.string != model.text { text.show(model.text) }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        private let model: NoteEditorModel

        init(model: NoteEditorModel) {
            self.model = model
        }

        func textDidChange(_ notification: Notification) {
            guard let text = notification.object as? NSTextView else { return }
            model.text = text.string
        }
    }
}

/// What is in the search capsule while a note is open: its text, under a line with the way back.
struct NoteEditorView: View {
    @AppStorage(AppLook.key) private var look = AppLook.initial
    @Environment(\.capsuleScale) private var scale
    @ObservedObject var model: NoteEditorModel
    var reminder: Date?
    let leadingInset: CGFloat
    let back: () -> Void
    var removeReminder: () -> Void = {}
    var export: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: scale(10)) {
                Button(action: back) { CapsuleChip(systemImage: "chevron.left", color: .sun) }
                    .buttonStyle(.plain)
                    .help(tr("Torna agli appunti"))
                    .accessibilityLabel(tr("Torna agli appunti"))
                Text(model.title)
                    .font(.system(size: scale.font(14), weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(status)
                    .font(.system(size: scale.font(11)))
                    .foregroundStyle([.failed, .leaving, .notExported].contains(model.state) ? CapsuleStyle.warning : CapsuleStyle.secondaryText)
                    .lineLimit(1)
                    .fixedSize()
                if let reminder {
                    Button(action: removeReminder) {
                        HStack(spacing: scale(6)) {
                            Image(systemName: "bell.fill")
                            Text(shortDate(reminder))
                            Image(systemName: "xmark").font(.system(size: scale.font(9), weight: .bold))
                        }
                    }
                    .buttonStyle(CapsuleButtonStyle())
                    .fixedSize()
                    .help(tr("Togli il promemoria"))
                    .accessibilityLabel(tr("Togli il promemoria di \(shortDate(reminder))"))
                }
                Button(action: export) { Image(systemName: "arrow.down.doc") }
                    .buttonStyle(CapsuleButtonStyle(isRound: true))
                    .help(tr("Esporta in PDF"))
                    .accessibilityLabel(tr("Esporta in PDF"))
                EscButton(help: tr("Torna agli appunti"), action: back)
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, scale(12))
            .frame(height: scale(CapsuleStyle.height))
            MarkdownEditor(
                model: model,
                look: MarkdownLook(scale: scale, accent: look == .dark ? .white : NSColor(CapsuleColor.sun.color))
            )
        }
    }

    private var status: String {
        switch model.state {
        case .saved: tr("Salvato")
        case .changed: tr("Salvo…")
        case .failed: tr("Non riesco a salvare")
        case .leaving: tr("Non salvato: Esc di nuovo per uscire")
        case .notExported: tr("Non riesco a creare il PDF")
        }
    }
}
