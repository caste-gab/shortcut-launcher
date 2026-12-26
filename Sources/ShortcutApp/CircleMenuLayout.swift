import Foundation

enum CircleMenuLayout {
    static let windowSize = CGSize(width: 460, height: 500)
    static let center = CGPoint(x: 230, y: 230)
    static let radius: CGFloat = 140
    static let backdropDiameter: CGFloat = 368
    static let iconSize: CGFloat = 48
    static let itemSize = CGSize(width: 72, height: 76)

    /// The chosen size, as far as the whole menu fits on the screen.
    static func scale(fitting visibleFrame: CGRect, chosen: CGFloat = 1) -> CGFloat {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else { return chosen }
        return min(
            chosen,
            min(
                visibleFrame.width / windowSize.width,
                visibleFrame.height / windowSize.height
            )
        )
    }

    static func itemCenter(
        index: Int,
        count: Int,
        radius: CGFloat = radius,
        center: CGPoint = center
    ) -> CGPoint {
        guard count > 0 else { return center }
        let step = (2 * Double.pi) / Double(count)
        let angle = Double.pi / 2 - step * Double(index)
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y - CGFloat(sin(angle)) * radius
        )
    }

    static func itemIndex(at point: CGPoint, count: Int) -> Int? {
        guard count > 0 else { return nil }
        for index in 0..<count {
            let center = itemCenter(index: index, count: count)
            let rect = CGRect(
                x: center.x - itemSize.width / 2,
                y: center.y - itemSize.height / 2,
                width: itemSize.width,
                height: itemSize.height
            )
            if rect.contains(point) { return index }
        }
        return nil
    }

    static func windowOrigin(
        cursor: CGPoint,
        visibleFrame: CGRect,
        size: CGSize = windowSize
    ) -> CGPoint {
        let maxX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
        let maxY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
        let x = min(max(cursor.x - size.width / 2, visibleFrame.minX), maxX)
        let y = min(max(cursor.y - size.height / 2, visibleFrame.minY), maxY)
        // The pointer can be between two points: macOS would make the window larger to cover both.
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

extension CGPoint {
    func scaled(by scale: CGFloat) -> CGPoint {
        CGPoint(x: x * scale, y: y * scale)
    }
}
