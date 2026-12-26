import AppKit
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

@MainActor
@main
enum ConversionActivationChecks {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("conversion-activation-checks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("Selezionato.md")
        let secondSource = root.appendingPathComponent("Selezionato due.md")
        try Data("# Titolo".utf8).write(to: source)
        try Data("# Secondo".utf8).write(to: secondSource)

        let singleCoordinator = ConversionOverlayCoordinator(selectedFileURLs: { [source] })
        singleCoordinator.chooseFileAndPresent()
        check(
            app.windows.contains { $0 is ConversionOverlayWindow && $0.isVisible },
            "single selected Finder file still opens the circular overlay"
        )
        singleCoordinator.close()

        let largeCoordinator = ConversionOverlayCoordinator(selectedFileURLs: { [source] }, size: { 1.5 })
        largeCoordinator.chooseFileAndPresent()
        let large = app.windows.first { $0 is ConversionOverlayWindow && $0.isVisible }
        check(
            large?.frame.size == CGSize(width: 1.5 * CircleMenuLayout.windowSize.width, height: 1.5 * CircleMenuLayout.windowSize.height),
            "the size chosen in Settings applies to the conversion menu"
        )
        largeCoordinator.close()

        let coordinator = ConversionOverlayCoordinator(selectedFileURLs: { [source, secondSource] })
        defer { coordinator.close() }
        coordinator.chooseFileAndPresent()

        let overlays = app.windows.filter { $0 is ConversionOverlayWindow }
        check(
            overlays.filter(\.isVisible).count == 1,
            "multiple selected Finder files open exactly one visible circular overlay"
        )
        check(
            !app.windows.contains { $0 is NSOpenPanel },
            "multiple selected Finder files do not open the file panel"
        )
    }
}
