import AppKit

@MainActor
enum ShortcutStatusBarIcon {
    static func makeTemplateImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }

            NSColor.black.setStroke()
            NSColor.black.setFill()

            let keyboard = NSBezierPath(
                roundedRect: NSRect(x: 1.5, y: 3.5, width: 15, height: 10.5),
                xRadius: 2,
                yRadius: 2
            )
            keyboard.lineWidth = 1.2
            keyboard.stroke()

            for x in [4.0, 6.7, 9.4, 12.1] {
                NSBezierPath(
                    roundedRect: NSRect(x: x, y: 10.4, width: 1.2, height: 0.9),
                    xRadius: 0.3,
                    yRadius: 0.3
                ).fill()
            }

            for x in [4.0, 6.7] {
                NSBezierPath(
                    roundedRect: NSRect(x: x, y: 7.3, width: 1.2, height: 0.9),
                    xRadius: 0.3,
                    yRadius: 0.3
                ).fill()
            }

            let arrow = NSBezierPath()
            arrow.lineWidth = 1.2
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.move(to: NSPoint(x: 9.7, y: 6.6))
            arrow.line(to: NSPoint(x: 13.2, y: 10.1))
            arrow.move(to: NSPoint(x: 11.0, y: 10.1))
            arrow.line(to: NSPoint(x: 13.2, y: 10.1))
            arrow.line(to: NSPoint(x: 13.2, y: 7.9))
            arrow.stroke()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Shortcut Launcher"
        return image
    }
}
