import Foundation

public enum Permission: String, CaseIterable, Decodable, Sendable {
    case control
    case screenRecording
    case microphone
    case notifications
    case localNetwork
}

public enum PermissionState: Equatable, Sendable {
    case missing
    case chosenAppsOnly
    case allowed
}

enum Decision {
    case undecided
    case denied
    case allowed
}
