import CoreGraphics

enum PanelPlacement {
    static let gap = 8.0

    static func frame(panel: CGSize, beside page: CGRect, in screen: CGRect) -> CGRect {
        let right = page.maxX + gap
        let left = page.minX - gap - panel.width
        let x = if right + panel.width <= screen.maxX {
            right
        } else if left >= screen.minX {
            left
        } else {
            screen.maxX - panel.width - gap
        }
        let y = min(max(page.midY - panel.height / 2, screen.minY + gap), screen.maxY - panel.height - gap)
        return CGRect(origin: CGPoint(x: x, y: y), size: panel)
    }
}
