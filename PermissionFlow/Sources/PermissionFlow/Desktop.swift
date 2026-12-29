import AppKit

@MainActor
struct Desktop {
    let visible: CGRect
    private let primaryHeight: CGFloat

    init?(containing window: CGRect) {
        guard let primary = NSScreen.screens.first else { return nil }
        primaryHeight = primary.frame.height
        let center = CGPoint(x: window.midX, y: primaryHeight - window.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? primary
        visible = CGRect(
            x: screen.visibleFrame.minX, y: primaryHeight - screen.visibleFrame.maxY,
            width: screen.visibleFrame.width, height: screen.visibleFrame.height
        )
    }

    func cocoa(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
