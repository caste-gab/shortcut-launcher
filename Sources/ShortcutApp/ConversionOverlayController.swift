import AppKit
import ShortcutCore
import SwiftUI

@MainActor
final class ConversionOverlayCoordinator: NSObject, NSWindowDelegate {
    private var window: ConversionOverlayWindow?
    private var model: ConversionMenuModel?
    private var keyMonitor: Any?
    private var panel: NSOpenPanel?

    private let selectedFileURLs: @MainActor () -> [URL]?
    private let size: @MainActor () -> CGFloat

    init(
        selectedFileURLs: @escaping @MainActor () -> [URL]? = {
            FinderSelectedFileProvider().selectedFileURLs()
        },
        size: @escaping @MainActor () -> CGFloat = { CapsuleSizePreference.value(from: .standard) }
    ) {
        self.selectedFileURLs = selectedFileURLs
        self.size = size
        super.init()
    }

    func chooseFileAndPresent() {
        guard panel == nil else { return }
        if let sourceURLs = selectedFileURLs(), !sourceURLs.isEmpty {
            close()
            show(sourceURLs: sourceURLs)
            return
        }
        close()
        NSApplication.shared.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = tr("Scegli il file da convertire")
        panel.prompt = tr("Converti")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        self.panel = panel
        panel.begin { [weak self, weak panel] response in
            Task { @MainActor [weak self, weak panel] in
                guard let self, let panel, self.panel === panel else { return }
                self.panel = nil
                guard response == .OK, !panel.urls.isEmpty else { return }
                self.show(sourceURLs: panel.urls)
            }
        }
    }

    func show(sourceURLs: [URL]) {
        guard !sourceURLs.isEmpty else { return }
        close()
        let model = ConversionMenuModel(sourceURLs: sourceURLs)
        model.onConversionSucceeded = { [weak self] in
            guard let self, !ConversionMenuPreference.value(from: .standard) else { return }
            self.close()
        }
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame
            ?? CGRect(origin: .zero, size: CircleMenuLayout.windowSize)
        let scale = CircleMenuLayout.scale(fitting: visibleFrame, chosen: self.size())
        let size = CGSize(
            width: CircleMenuLayout.windowSize.width * scale,
            height: CircleMenuLayout.windowSize.height * scale
        )
        let origin = CircleMenuLayout.windowOrigin(
            cursor: cursor,
            visibleFrame: visibleFrame,
            size: size
        )
        let view = CircleConversionMenuView(
            model: model,
            onDismiss: { [weak self] in self?.close() },
            layoutScale: scale
        )
        let window = ConversionOverlayWindow(contentRect: CGRect(origin: origin, size: size))
        window.contentView = NSHostingView(rootView: view)
        window.delegate = self
        self.window = window
        self.model = model
        installKeyMonitor()
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        model?.cancel()
        model = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    private func installKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            guard let self else { return event }
            if let model = self.model, model.isConverting {
                model.cancel()
            } else {
                self.close()
            }
            return nil
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let model, !model.isConverting else { return }
        close()
    }

    func windowWillClose(_ notification: Notification) {
        guard window === notification.object as? NSWindow else { return }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        model?.cancel()
        model = nil
        window = nil
    }
}

final class ConversionOverlayWindow: NSWindow {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        appearance = CapsuleStyle.appearance
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
