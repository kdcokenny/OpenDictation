import CoreGraphics
import Foundation
import Testing
@testable import PermissionFlow

@Suite struct ControlState {
    @Test(arguments: [
        (false, nil, PermissionState.missing), (false, false, .missing), (true, nil, .allowed),
        (true, true, .allowed), (true, false, .chosenAppsOnly)
    ] as [(Bool, Bool?, PermissionState)])
    @MainActor func oneAllowedAppIsNotAllApps(isTrusted: Bool, forAllApps: Bool?, expected: PermissionState) {
        #expect(PermissionSystem.controlState(isTrusted: isTrusted, isTrustedForAllApps: forAllApps) == expected)
    }
}

@Suite struct GuideWords {
    private func guides(_ major: Int, _ minor: Int, words: [String: Any] = [:]) -> Guides {
        Guides(words: SystemWords(words: words), version: .init(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }

    @Test func theAddMenuBelongsTo27Point3() {
        #expect(guides(27, 3).guide(for: .control).steps.count == 5)
        #expect(guides(28, 0).guide(for: .control).steps.count == 5)
        #expect(guides(27, 2).guide(for: .control).steps.count == 2)
        #expect(guides(26, 6).guide(for: .control).steps.count == 2)
    }

    @Test func thePermissionHasTheNameOfTheRunningSystem() {
        #expect(guides(26, 6).title(of: .control) == "Accessibility")
        #expect(guides(27, 0).title(of: .control) == "Device Control and Data Access")
    }

    @Test func buttonsHaveTheNamesOfTheRunningSystem() {
        let german = guides(27, 3, words: ["QUIT_LATER": "Später"])
        #expect(german.guide(for: .screenRecording).steps.last?.parts.contains(.name("Später")) == true)
    }
}

@Suite struct Progress {
    private static let settings = SettingsWindows.settingsBundleID
    private let page = SettingsWindows.Window(number: 1, owner: settings, layer: 0, frame: CGRect(x: 100, y: 50, width: 720, height: 620))

    private func seen(_ others: SettingsWindows.Window...) -> SettingsWindows {
        SettingsWindows(windows: [page] + others, settingsOwner: Self.settings)!
    }

    private func window(_ number: Int, _ owner: String = settings, layer: Int = 0) -> SettingsWindows.Window {
        SettingsWindows.Window(number: number, owner: owner, layer: layer, frame: CGRect(x: 300, y: 200, width: 260, height: 220))
    }

    private func progress(_ permission: Permission) -> StepProgress {
        StepProgress(steps: Guides(
            words: SystemWords(words: [:]), version: .init(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        ).guide(for: permission).steps)
    }

    @Test func controlGoesThroughMenuDialogsAndAuthentication() {
        var progress = progress(.control)
        let scenes = [
            seen(), seen(window(2, layer: 101)), seen(window(3)), seen(window(3)), seen(window(4)), seen(window(5)),
            seen(window(5), window(6, "com.apple.SecurityAgent"))
        ]
        #expect(scenes.map { progress.observe($0); return progress.current } == [0, 1, 2, 2, 3, 3, 4])
    }

    @Test func goingBackToTheListStartsAgain() {
        var progress = progress(.control)
        progress.observe(seen(window(3)))
        progress.observe(seen())
        #expect(progress.current == 0)
    }

    @Test func theQuitQuestionIsTheLastStepOfScreenRecording() {
        var progress = progress(.screenRecording)
        progress.observe(seen(window(2, "com.apple.appkit.xpc.openAndSavePanelService")))
        #expect(progress.current == 2)
        progress.observe(seen(window(3)))
        #expect(progress.current == 4)
    }

    @Test func windowsElsewhereSayNothing() {
        var progress = progress(.control)
        progress.observe(seen(window(9, "com.example.other")))
        #expect(progress.current == 0)
    }
}

@Suite struct Placement {
    private let panel = CGSize(width: 294, height: 387)
    private let screen = CGRect(x: 0, y: 30, width: 1440, height: 780)

    @Test func standsRightOfThePage() {
        let page = CGRect(x: 150, y: 55, width: 723, height: 625)
        #expect(PanelPlacement.frame(panel: panel, beside: page, in: screen).origin == CGPoint(x: 881, y: 174))
    }

    @Test func standsLeftWhenThereIsNoRoomRight() {
        let page = CGRect(x: 700, y: 55, width: 723, height: 625)
        #expect(PanelPlacement.frame(panel: panel, beside: page, in: screen).maxX == 692)
    }

    @Test(arguments: [CGRect(x: 0, y: 30, width: 1440, height: 780), CGRect(x: 200, y: 700, width: 1100, height: 100)])
    func staysOnTheScreen(page: CGRect) {
        #expect(screen.contains(PanelPlacement.frame(panel: panel, beside: page, in: screen)))
    }
}

@Suite @MainActor struct Flow {
    private final class Mac { var states: [Permission: PermissionState] = [:] }

    private func flow(_ mac: Mac) -> PermissionFlow {
        PermissionFlow(
            content: FlowContent(
                appName: "Test", subtitle: "", rows: [.init(.control, purpose: ""), .init(.microphone, purpose: "")],
                disclosure: "", learnMore: URL(string: "https://example.com")!
            ),
            system: PermissionSystem(state: { mac.states[$0] ?? .missing }, request: { _ in .answered })
        )
    }

    @Test func chosenAppsOnlyDoesNotCompleteTheFlow() {
        let mac = Mac()
        mac.states = [.control: .chosenAppsOnly, .microphone: .allowed]
        #expect(!flow(mac).isComplete)
        #expect(!flow(mac).isAllowed(.control))
    }

    @Test func tellsTheAppWhenAPermissionComesAndGoes() {
        let mac = Mac(), flow = flow(mac)
        var changes = 0
        flow.onChange = { changes += 1 }
        flow.refresh()
        mac.states[.control] = .allowed
        flow.refresh()
        flow.refresh()
        mac.states[.control] = .missing
        flow.refresh()
        #expect(changes == 2)
    }
}
