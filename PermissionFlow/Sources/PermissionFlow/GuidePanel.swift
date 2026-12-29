import AppKit

final class GuidePanel: NSPanel {
    private var target: CGRect?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(NSWindow.Level.modalPanel.rawValue + 1)
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        alphaValue = 0
    }

    override var canBecomeKey: Bool { false }

    func stand(at target: CGRect, glides: Bool) {
        guard !isVisible || target != self.target else { return }
        self.target = target
        if !isVisible {
            setFrame(target.offsetBy(dx: -24, dy: 0), display: true)
            orderFrontRegardless()
            move(duration: 0.35) {
                $0.setFrame(target, display: true)
                $0.alphaValue = 1
            }
        } else if glides {
            move(duration: 0.35) { $0.setFrame(target, display: true) }
        } else {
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
