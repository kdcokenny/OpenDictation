import AppKit
import SwiftUI

@MainActor
@Observable
final class SettingsTour {
    let guide: Guide
    let content: FlowContent
    let comeBack: () -> Void
    private(set) var progress: StepProgress
    @ObservationIgnored private let isAllowed: () -> Bool
    @ObservationIgnored private var allowedSince: Date?
    @ObservationIgnored private let panel = GuidePanel()
    @ObservationIgnored private var following: Task<Void, Never>?

    init(guide: Guide, content: FlowContent, isAllowed: @escaping () -> Bool, comeBack: @escaping () -> Void) {
        self.guide = guide
        self.content = content
        self.isAllowed = isAllowed
        self.comeBack = comeBack
        progress = StepProgress(steps: guide.steps)
        panel.contentView = ClickThroughHost(rootView: LivePanel(tour: self))
        NSWorkspace.shared.open(guide.page)
        following = Task { [weak self] in
            while !Task.isCancelled {
                self?.follow()
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    func end() {
        following?.cancel()
        panel.leave()
    }

    private func follow() {
        let settings = SettingsWindows.onScreen()
        if isFinished(settings) { return comeBack() }
        guard let settings, let desktop = Desktop(containing: settings.page) else { return panel.leave() }
        progress.observe(settings)
        let size = panel.contentView?.fittingSize ?? .zero
        panel.stand(at: desktop.cocoa(PanelPlacement.frame(panel: size, beside: settings.page, in: desktop.visible)))
    }
}

private extension SettingsTour {
    static let timeForAnotherDialog = 1.5

    func isFinished(_ settings: SettingsWindows?) -> Bool {
        guard isAllowed(), settings?.scene.moment ?? .list == .list else {
            allowedSince = nil
            return false
        }
        let since = allowedSince ?? .now
        allowedSince = since
        let isDialogDue = settings != nil && guide.steps.last?.moment == .dialog && !progress.hasReachedEnd
        return !isDialogDue || since.timeIntervalSinceNow < -Self.timeForAnotherDialog
    }
}

private struct LivePanel: View {
    let tour: SettingsTour

    var body: some View {
        PanelView(
            guide: tour.guide,
            appName: tour.content.appName,
            appURL: tour.content.appURL,
            currentStep: tour.progress.current,
            back: tour.comeBack
        )
        .background(.ultraThickMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Look.ink(0.12), lineWidth: 1) }
    }
}

private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
