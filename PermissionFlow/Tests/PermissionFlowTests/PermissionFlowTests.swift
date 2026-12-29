import CoreGraphics
import Foundation
import PermissionFlowC
import PermissionFlowHeader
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

@Suite @MainActor struct Dialogs {
    private func ask(_ decision: Decision) async -> (request: PermissionSystem.Request, dialogs: Int) {
        var dialogs = 0
        let request = await PermissionSystem.askOnce(decision) { dialogs += 1 }
        return (request, dialogs)
    }

    @Test func macOSAsksFirst() async {
        #expect(await ask(.undecided) == (.answered, 1))
    }

    @Test func afterANoOnlySystemSettingsHelp() async {
        #expect(await ask(.denied) == (.needsSystemSettings, 0))
    }
}

class ArchiveEntry: NSObject, NSCoding {
    let fields: [String: Any]

    init(_ fields: [String: Any]) { self.fields = fields }
    required init?(coder: NSCoder) { nil }

    func encode(with coder: NSCoder) {
        for (key, value) in fields {
            if let flag = value as? Bool { coder.encode(flag, forKey: key) } else { coder.encode(value, forKey: key) }
        }
    }
}

final class ConfigurationEntry: ArchiveEntry {}
final class PathControllerEntry: ArchiveEntry {}
final class RuleEntry: ArchiveEntry {}

@Suite struct LocalNetworkFile {
    private let user = UUID()

    private func archive(_ rules: [(identifier: String, path: String?, isDecided: Bool, isDenied: Bool)], of owner: UUID) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName("NEConfiguration", for: ConfigurationEntry.self)
        archiver.setClassName("NEPathController", for: PathControllerEntry.self)
        archiver.setClassName("NEPathRule", for: RuleEntry.self)
        let rules = rules.map { rule in
            var fields: [String: Any] = [
                "SigningIdentifier": rule.identifier, "MulticastPreferenceSet": rule.isDecided, "DenyMulticast": rule.isDenied
            ]
            fields["Path"] = rule.path
            return RuleEntry(fields)
        }
        archiver.encode(1, forKey: "Version")
        archiver.encode(
            ConfigurationEntry(["Name": "com.apple.preferences.networkprivacy-\(owner.uuidString)", "PathController": PathControllerEntry(["Rules": rules])]),
            forKey: UUID().uuidString
        )
        return archiver.encodedData
    }

    @Test func knowsWhatThisUserDecided() throws {
        let data = archive([("new", nil, false, true), ("no", nil, true, true), ("yes", nil, true, false)], of: user)
        let rules = try #require(LocalNetworkRules(archive: data, user: user))
        let programs = ["new", "no", "yes", "never seen"].map { SignedProgram(identifier: $0, path: "/Applications/\($0).app") }
        #expect(programs.map(rules.decision) == [.undecided, .denied, .allowed, .undecided])
    }

    @Test func aHelperHasItsOwnDecision() throws {
        let data = archive([
            ("app", nil, true, false), ("helper", "/helper", true, true), ("helper", "/old/helper", true, false),
            ("shared", nil, false, true), ("shared", "/shared", true, false)
        ], of: user)
        let rules = try #require(LocalNetworkRules(archive: data, user: user))
        let programs = [("app", "/App.app"), ("helper", "/helper"), ("helper", "/new/helper"), ("shared", "/shared")]
            .map { SignedProgram(identifier: $0.0, path: $0.1) }
        #expect(programs.map(rules.decision) == [.allowed, .denied, .undecided, .undecided])
    }

    @Test func knowsProgramsByTheirSignature() {
        #expect(SignedProgram(at: URL(filePath: "/usr/bin/true"))?.identifier == "com.apple.true")
        #expect(SignedProgram(at: URL(filePath: "/System/Applications/Calculator.app"))?.identifier == "com.apple.calculator")
        #expect(SignedProgram(at: URL(filePath: "/nowhere")) == nil)
    }

    @Test func thePanelNamesTheProgramInTheList() {
        let content = { (helper: String) in
            FlowContent(
                appName: "App", subtitle: "", rows: [], networkHelper: NetworkHelper(program: URL(filePath: helper), ask: {}),
                disclosure: "", learnMore: URL(string: "https://example.com")!
            )
        }
        #expect(content("/usr/local/bin/app-agent").nameInSystemSettings(for: .localNetwork) == "app-agent")
        #expect(content("/Library/App Agent.app").nameInSystemSettings(for: .localNetwork) == "App Agent")
        #expect(content("/usr/local/bin/app-agent").nameInSystemSettings(for: .microphone) == "App")
    }

    @Test func saysNothingAboutOtherUsersAndOtherFiles() {
        #expect(LocalNetworkRules(archive: archive([("yes", nil, true, false)], of: UUID()), user: user) == nil)
        #expect(LocalNetworkRules(archive: Data("something else".utf8), user: user) == nil)
    }
}

@Suite(.serialized) struct CInterface {
    private func prepare(_ content: String) -> String? {
        permission_flow_prepare(content, nil, nil).map { message in
            defer { free(message) }
            return String(cString: message)
        }
    }

    private func content(rows: String) -> String {
        #"{"subtitle": "", "rows": [\#(rows)], "disclosure": "", "learnMore": "https://example.com"}"#
    }

    @Test func saysWhatIsWrongWithTheContent() {
        #expect(prepare(content(rows: #"{"permission": "camera", "purpose": ""}"#))?.contains("camera") == true)
        #expect(prepare("{}")?.contains("subtitle") == true)
    }

    @Test func knowsTheStateOfARow() {
        #expect(prepare(content(rows: #"{"permission": "microphone", "purpose": ""}"#)) == nil)
        #expect(permission_flow_state("camera") == PERMISSION_FLOW_UNKNOWN.rawValue)
        #expect((PERMISSION_FLOW_MISSING.rawValue...PERMISSION_FLOW_ALLOWED.rawValue).contains(permission_flow_state("microphone")))
    }

    @Test func aHelperThatWasNeverAskedIsMissing() {
        permission_flow_use_network_helper("/usr/bin/true", { _ in }, nil)
        #expect(prepare(content(rows: #"{"permission": "localNetwork", "purpose": ""}"#)) == nil)
        #expect(permission_flow_state("localNetwork") == PERMISSION_FLOW_MISSING.rawValue)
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

    @Test(arguments: [(Permission.microphone, 2), (.notifications, 1), (.localNetwork, 1)])
    func aPermissionWithItsOwnDialogHasOneGuide(permission: Permission, steps: Int) {
        #expect(guides(26, 6).guide(for: permission).steps.count == steps)
        #expect(guides(27, 3).guide(for: permission).steps == guides(26, 6).guide(for: permission).steps)
    }

    @Test func buttonsHaveTheNamesOfTheRunningSystem() {
        let german = guides(27, 3, words: ["QUIT_LATER": "Später"])
        #expect(german.guide(for: .screenRecording).steps.last?.parts.contains(.name("Später")) == true)
    }

    @Test(arguments: [
        ("QUIT_LATER", "Later"), ("ADD", "Add"), ("QUIT_APP", "Quit & Reopen"), ("USE_PASSWORD", "Use Password…"), ("system.preferences", "Modify Settings"),
        ("Allow notifications", "Allow notifications"), ("LOCAL_NETWORK", "Local Network")
    ])
    func thisMacKnowsTheButtonsInGerman(key: String, english: String) {
        #expect(SystemWords(preferredLanguages: ["en"])[.init(key: key, english: "")] == english)
        #expect(![english, ""].contains(SystemWords(preferredLanguages: ["de"])[.init(key: key, english: "")]))
    }
}

@Suite struct Progress {
    private typealias Window = SettingsWindows.Window
    private static let settings = SettingsWindows.settingsBundleID
    private static let page = Window(number: 79, owner: settings, layer: 0, frame: CGRect(x: 350, y: 115, width: 740, height: 625))
    private static let menu = Window(
        number: 86, owner: "com.apple.settings.PrivacySecurity.extension", layer: 101,
        frame: CGRect(x: 529, y: 553, width: 291, height: 243)
    )
    private static let choice = dialog(88, y: 258, width: 540, height: 338)
    private static let warnings = dialog(88, y: 167, width: 540, height: 600)
    private static let password = dialog(91, y: 235, width: 260, height: 385)
    private static let quitQuestion = dialog(95, y: 287, width: 260, height: 219)
    private static let filePicker = Window(number: 102, owner: settings, layer: 8, frame: CGRect(x: 280, y: 117, width: 880, height: 448))

    private static func dialog(_ number: Int, y: Double, width: Double, height: Double) -> Window {
        Window(number: number, owner: settings, layer: 0, frame: CGRect(x: 720 - width / 2, y: y, width: width, height: height))
    }

    private struct Walk {
        var progress: StepProgress
        var time = Date(timeIntervalSinceReferenceDate: 0)

        init(_ permission: Permission, _ major: Int, _ minor: Int) {
            let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
            progress = StepProgress(steps: Guides(words: SystemWords(words: [:]), version: version).guide(for: permission).steps)
        }

        mutating func see(_ front: Window..., isAllowed: Bool = false, for duration: TimeInterval = 1) -> Int {
            let scene = SettingsWindows(windows: front + [Progress.page])!.scene(isAllowed: isAllowed)
            for tick in 0...Int(duration / 0.06) { progress.observe(scene, at: time + Double(tick) * 0.06) }
            time += duration
            return progress.current + 1
        }
    }

    @Test func controlOn27Point3() {
        var walk = Walk(.control, 27, 3)
        #expect(walk.see() == 1)
        #expect(walk.see(Self.menu) == 2)
        #expect(walk.see(for: 0.3) == 2)
        #expect(walk.see(Self.choice) == 3)
        #expect(walk.see(Self.dialog(88, y: 167, width: 540, height: 547), for: 0.05) == 3)
        #expect(walk.see(Self.dialog(88, y: 182, width: 540, height: 585)) == 4)
        #expect(walk.see(Self.warnings) == 4)
        #expect(walk.see(Self.dialog(91, y: 246, width: 246, height: 364), Self.warnings, for: 0.05) == 4)
        #expect(walk.see(Self.password, Self.warnings) == 5)
        #expect(walk.see(Self.warnings, isAllowed: true) == 5)
    }

    @Test func cancellingThePasswordGoesBackToTheWarnings() {
        var walk = Walk(.control, 27, 3)
        _ = (walk.see(Self.menu), walk.see(Self.choice), walk.see(Self.warnings))
        #expect(walk.see(Self.password, Self.warnings) == 5)
        #expect(walk.see(Self.warnings) == 4)
        #expect(walk.see(Self.dialog(92, y: 235, width: 260, height: 385), Self.warnings) == 5)
    }

    @Test func choosingSingleAppsIsNoStepOfTheGuide() {
        var walk = Walk(.control, 27, 3)
        let chosenApps = Self.dialog(160, y: 256, width: 460, height: 343)
        _ = walk.see(Self.menu)
        #expect(walk.see(Self.choice) == 3)
        #expect(walk.see(for: 0.2) == 3)
        #expect(walk.see(chosenApps) == 3)
        #expect(walk.see(Self.filePicker, chosenApps) == 3)
        #expect(walk.see(Self.dialog(168, y: 259, width: 260, height: 337), chosenApps) == 3)
        #expect(!walk.progress.isAbandoned)
        _ = walk.see()
        #expect(walk.progress.isAbandoned)
    }

    @Test func cancellingTheChoiceStaysInTheGuide() {
        var walk = Walk(.control, 27, 3)
        _ = (walk.see(Self.menu), walk.see(Self.choice))
        #expect(walk.see() == 1)
        #expect(!walk.progress.isAbandoned)
        #expect(walk.see(Self.menu) == 2)
        #expect(walk.see(Self.dialog(170, y: 258, width: 540, height: 338)) == 3)
    }

    @Test func closingTheMenuGoesBackToTheList() {
        var walk = Walk(.control, 27, 3)
        #expect(walk.see(Self.menu) == 2)
        #expect(walk.see() == 1)
        #expect(walk.see(Self.menu) == 2)
    }

    @Test func screenRecordingOn27Point3() {
        var walk = Walk(.screenRecording, 27, 3)
        #expect(walk.see() == 1)
        #expect(walk.see(Self.password) == 2)
        #expect(walk.see(Self.filePicker) == 3)
        walk.progress.dropped()
        #expect(walk.see(Self.filePicker) == 4)
        #expect(walk.see(Self.quitQuestion) == 4)
        #expect(walk.see(Self.quitQuestion, isAllowed: true) == 5)
        #expect(walk.progress.isAtTheEnd)
    }

    @Test func screenRecordingWithoutPassword() {
        var walk = Walk(.screenRecording, 27, 3)
        #expect(walk.see(Self.filePicker) == 3)
        var before = Walk(.screenRecording, 26, 6)
        #expect(before.see(Self.password) == 2)
        #expect(before.see(for: 0.2) == 2)
        #expect(before.see(Self.quitQuestion, isAllowed: true) == 3)
    }

    @Test func windowsOfOtherAppsSayNothing() {
        var walk = Walk(.control, 27, 3)
        #expect(walk.see(Window(number: 9, owner: "com.example.other", layer: 0, frame: Self.choice.frame)) == 1)
    }

    @Test func thePanelStandsBesideTheFilePickerButNotBesideTheMenu() {
        #expect(SettingsWindows(windows: [Self.menu, Self.page])?.occupied == Self.page.frame)
        #expect(SettingsWindows(windows: [Self.filePicker, Self.page])?.occupied == CGRect(x: 280, y: 115, width: 880, height: 625))
    }

    @Test func aTallDialogDoesNotMoveThePanel() {
        #expect(SettingsWindows(windows: [Self.warnings, Self.page])?.occupied == Self.page.frame)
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
