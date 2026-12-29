import AppKit
import SwiftUI

final class PageWindow: NSWindow {
    init(flow: PermissionFlow) {
        super.init(
            contentRect: CGRect(origin: .zero, size: PageView.size(rows: flow.content.rows.count)),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = flow.content.appName
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        let page = NSHostingView(rootView: LivePage(flow: flow).ignoresSafeArea())
        page.sizingOptions = []
        page.frame = CGRect(origin: .zero, size: frame.size)
        page.autoresizingMask = [.width, .height]
        contentView?.addSubview(page)
        center()
    }
}

private struct LivePage: View {
    @ObservedObject var flow: PermissionFlow

    var body: some View {
        PageView(
            content: flow.content,
            title: flow.guides.title,
            states: flow.states,
            allow: flow.allow,
            back: flow.close,
            finish: flow.close
        )
    }
}
