import ApplicationServices
import AVFoundation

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

    public static let macOS = PermissionSystem(state: currentState, request: ask)

    private static func currentState(of permission: Permission) -> PermissionState {
        switch permission {
        case .control:
            controlState(
                isTrusted: AXIsProcessTrusted(),
                isTrustedForAllApps: AllAppsTrust.options.map { AXIsProcessTrustedWithOptions($0) }
            )
        case .screenRecording:
            ScreenCapture.isAllowed ? .allowed : .missing
        case .microphone:
            AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? .allowed : .missing
        }
    }

    static func controlState(isTrusted: Bool, isTrustedForAllApps: Bool?) -> PermissionState {
        guard isTrusted else { return .missing }
        return isTrustedForAllApps == false ? .chosenAppsOnly : .allowed
    }

    private static func ask(for permission: Permission) async -> Request {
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
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
                return .needsSystemSettings
            }
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            return .answered
        }
    }
}
