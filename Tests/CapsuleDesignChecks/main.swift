import AppKit
import ShortcutCore
import SwiftUI

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError("FAIL: \(message)") }
    print("PASS: \(message)")
}

/// WCAG contrast between two grays from 0 (black) to 1 (white).
func contrast(_ first: Double, _ second: Double) -> Double {
    func luminance(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    let (light, dark) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
    return (light + 0.05) / (dark + 0.05)
}

func white(_ opacity: Double, over background: Double) -> Double {
    background + (1 - background) * opacity
}

@MainActor
func textFields(in view: NSView) -> [NSTextField] {
    ((view as? NSTextField).map { [$0] } ?? []) + view.subviews.flatMap(textFields)
}

@MainActor
func snapshot(_ view: NSView) -> NSBitmapImageRep {
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    return image
}

@MainActor
func editorWindow(systemTheme: NSAppearance.Name, _ editor: ShortcutEditorModel) async throws -> NSWindow {
    NSApplication.shared.appearance = NSAppearance(named: systemTheme)
    let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 460, height: 460),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    CapsuleStyle.apply(to: window)
    let view = NSHostingView(rootView: ShortcutEditorView(editor: editor, onSave: {}, onCancel: {}))
    window.contentView = view
    window.setContentSize(CGSize(width: 460, height: view.fittingSize.height))
    try await Task.sleep(for: .milliseconds(300))
    return window
}

@MainActor
@main
enum CapsuleDesignChecks {
    static func main() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        NSApplication.shared.setActivationPolicy(.accessory)

        // The worst case is a white desktop behind the glass and the pointer over a capsule.
        let glass = 1 - CapsuleStyle.glassOpacity
        let row = white(CapsuleStyle.hoverFillOpacity, over: glass)
        check(contrast(1, row) >= 7, "main text is readable on the lightest capsule")
        check(
            contrast(white(CapsuleStyle.secondaryTextOpacity, over: row), row) >= 4.5,
            "secondary text is readable on the lightest capsule"
        )

        let light = try await editorWindow(systemTheme: .aqua, ShortcutEditorModel(existing: nil))
        let dark = try await editorWindow(systemTheme: .darkAqua, ShortcutEditorModel(existing: nil))
        let lightImage = snapshot(light.contentView!)
        let darkImage = snapshot(dark.contentView!)
        check(
            lightImage.size == darkImage.size && lightImage.tiffRepresentation == darkImage.tiffRepresentation,
            "the editor looks the same with a light or dark system theme"
        )
        let corner = lightImage.colorAt(x: 6, y: lightImage.pixelsHigh - 6)!.usingColorSpace(.deviceRGB)!
        check(corner.brightnessComponent < 0.25, "the editor has the dark background of the capsule")

        for choice in [ShortcutActionChoice.application, .website, .fileOrFolder] {
            let editor = ShortcutEditorModel(existing: nil)
            editor.actionChoice = choice
            editor.name = "Name"
            let window = try await editorWindow(systemTheme: .aqua, editor)
            let fields = textFields(in: window.contentView!).filter(\.isEditable)
            check(
                fields.count == 2 && fields.allSatisfy { [.left, .natural].contains($0.alignment) },
                "“\(choice.title)” has a name and a target, both left aligned"
            )
            check(
                fields.allSatisfy { !$0.visibleRect.isEmpty && !$0.isBezeled && !$0.drawsBackground },
                "“\(choice.title)” draws its fields as capsules, all in view"
            )
        }
    }
}
