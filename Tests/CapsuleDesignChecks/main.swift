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
    let view = NSHostingView(rootView: ShortcutEditorView(editor: editor, onSave: {}, onCancel: {}).capsuleWindow(.sun))
    window.contentView = view
    CapsuleStyle.apply(to: window)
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

        /// WCAG contrast of black text, solid or not, on one of the colors of the app.
        func inkContrast(_ opacity: Double, on color: CapsuleColor) -> Double {
            func luminance(_ parts: [Double]) -> Double {
                zip(parts, [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
                    sum + part.1 * (part.0 <= 0.04045 ? part.0 / 12.92 : pow((part.0 + 0.055) / 1.055, 2.4))
                }
            }
            return (luminance(color.parts) + 0.05) / (luminance(color.parts.map { $0 * (1 - opacity) }) + 0.05)
        }
        check(CapsuleColor.allCases.allSatisfy { inkContrast(WindowText.inkOpacity, on: $0) >= 7 }, "main text is readable on every color")
        check(CapsuleColor.allCases.allSatisfy { inkContrast(WindowText.secondaryInkOpacity, on: $0) >= 4.5 }, "secondary text is readable on every color")

        let defaults = UserDefaults.standard
        defer { [AppLook.key, Motion.key].forEach(defaults.removeObject) }
        check(AppLook.value(from: defaults) == .dark && AppLook.allCases.count == 3, "the app starts all dark, and has two other looks")
        defaults.set("mai esistito", forKey: AppLook.key)
        check(AppLook.value(from: defaults) == .dark, "an unknown look gives way to the dark one")
        defaults.set(false, forKey: Motion.key)
        check(!Motion.isOn, "the animations can be turned off")

        defaults.removeObject(forKey: AppLook.key)
        let first = snapshot(try await editorWindow(systemTheme: .aqua, ShortcutEditorModel(existing: nil)).contentView!)
        check(
            first.colorAt(x: 6, y: first.pixelsHigh - 6)!.usingColorSpace(.sRGB)!.brightnessComponent < 0.25,
            "the windows are dark the first time the app is opened"
        )

        for look in AppLook.allCases {
            defaults.set(look.rawValue, forKey: AppLook.key)
            let light = snapshot(try await editorWindow(systemTheme: .aqua, ShortcutEditorModel(existing: nil)).contentView!)
            let dark = snapshot(try await editorWindow(systemTheme: .darkAqua, ShortcutEditorModel(existing: nil)).contentView!)
            check(
                light.size == dark.size && light.tiffRepresentation == dark.tiffRepresentation,
                "\(look): the editor looks the same with a light or dark system theme"
            )
            let corner = light.colorAt(x: 6, y: light.pixelsHigh - 6)!.usingColorSpace(.sRGB)!
            let isColored = corner.brightnessComponent > 0.8 && corner.saturationComponent > 0.4
            check(isColored == (look == .windows) && (isColored || corner.brightnessComponent < 0.25), "\(look): the background of the editor is the right one")
        }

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
