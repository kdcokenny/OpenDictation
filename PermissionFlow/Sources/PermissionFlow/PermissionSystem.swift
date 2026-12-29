import ApplicationServices

@MainActor
public struct PermissionSystem {
    public enum Request: Equatable, Sendable {
        case answered
        case needsSystemSettings
    }

    public var state: @MainActor (Permission) -> PermissionState
    public var request: @MainActor (Permission) async -> Request

    public init(
        state: @escaping @MainActor (Permission) -> PermissionState,
        request: @escaping @MainActor (Permission) async -> Request
    ) {
        self.state = state
        self.request = request
    }

    public static let macOS = macOS(networkHelper: nil)

    static func macOS(networkHelper: NetworkHelper?) -> PermissionSystem {
        let localNetwork = LocalNetwork(helper: networkHelper)
        return PermissionSystem(
            state: { currentState(of: $0, localNetwork) },
            request: { await ask(for: $0, localNetwork) }
        )
    }

    private static func currentState(of permission: Permission, _ localNetwork: LocalNetwork) -> PermissionState {
        switch permission {
        case .control:
            controlState(
                isTrusted: AXIsProcessTrusted(),
                isTrustedForAllApps: AllAppsTrust.options.map { AXIsProcessTrustedWithOptions($0) }
            )
        case .screenRecording:
            ScreenCapture.isAllowed ? .allowed : .missing
        case .microphone:
            state(after: Microphone.decision)
        case .notifications:
            state(after: Notifications.decision)
        case .localNetwork:
            state(after: localNetwork.decision)
        }
    }

    static func controlState(isTrusted: Bool, isTrustedForAllApps: Bool?) -> PermissionState {
        guard isTrusted else { return .missing }
        return isTrustedForAllApps == false ? .chosenAppsOnly : .allowed
    }

    private static func state(after decision: Decision) -> PermissionState {
        decision == .allowed ? .allowed : .missing
    }

    private static func ask(for permission: Permission, _ localNetwork: LocalNetwork) async -> Request {
        switch permission {
        case .control:
            await Registration.forget(["Accessibility"] + (Guides.running.hasProtectionOverride ? ["AccessibilityPerTarget"] : []))
            await FreshProcess.isTrusted()
            return .needsSystemSettings
        case .screenRecording:
            await Registration.forget(["ScreenCapture"])
            if !Guides.running.hasProtectionOverride { CGRequestScreenCaptureAccess() }
            return .needsSystemSettings
        case .microphone:
            return await askOnce(Microphone.decision, dialog: Microphone.ask)
        case .notifications:
            return await askOnce(Notifications.decision, dialog: Notifications.ask)
        case .localNetwork:
            let request = await askOnce(localNetwork.decision) { localNetwork.ask() }
            if request == .needsSystemSettings { await SettingsWindows.closeWithTheirOldList() }
            return request
        }
    }

    static func askOnce(_ decision: Decision, dialog: () async -> Void) async -> Request {
        guard decision == .undecided else { return .needsSystemSettings }
        await dialog()
        return .answered
    }
}
