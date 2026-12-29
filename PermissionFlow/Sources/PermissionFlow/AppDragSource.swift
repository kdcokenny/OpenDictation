import AppKit
import SwiftUI

struct AppDragSource: NSViewRepresentable {
    let app: URL
    let dropped: () -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.app = app
        view.dropped = dropped
    }

    final class DragView: NSView, NSDraggingSource {
        private static let iconSize = 64.0

        var app: URL?
        var dropped: () -> Void = {}

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard let app else { return }
            let item = NSDraggingItem(pasteboardWriter: app as NSURL)
            let point = convert(event.locationInWindow, from: nil)
            let frame = CGRect(x: point.x, y: point.y, width: 0, height: 0).insetBy(dx: -Self.iconSize / 2, dy: -Self.iconSize / 2)
            item.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: app.path))
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy, .generic, .link]
        }

        func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
            if operation != [] { dropped() }
        }
    }
}
