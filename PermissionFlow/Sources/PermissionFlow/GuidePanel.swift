import AppKit

final class GuidePanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        alphaValue = 0
    }

    override var canBecomeKey: Bool { false }

    func stand(at target: CGRect) {
        if !isVisible {
            setFrame(target.offsetBy(dx: -24, dy: 0), display: true)
            orderFrontRegardless()
            move(duration: 0.35) {
                $0.setFrame(target, display: true)
                $0.alphaValue = 1
            }
        } else if frame != target, alphaValue == 1 {
            setFrame(target, display: true)
        }
    }

    func leave() {
        guard isVisible else { return }
        move(duration: 0.2) { $0.alphaValue = 0 } completion: { [self] in orderOut(nil) }
    }

    private func move(duration: Double, _ changes: (GuidePanel) -> Void, completion: @escaping @MainActor () -> Void = {}) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            changes(animator())
        } completionHandler: { MainActor.assumeIsolated(completion) }
    }
}
