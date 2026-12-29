import Foundation

public enum Permission: String, CaseIterable, Sendable {
    case control
    case screenRecording
    case microphone
}

public enum PermissionState: Equatable, Sendable {
    case missing
    case chosenAppsOnly
    case allowed
}
