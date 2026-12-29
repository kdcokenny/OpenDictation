import AppKit
import UniformTypeIdentifiers

enum SystemIcon {
    @MainActor static var systemSettings: NSImage {
        icon(ofApp: "System Settings.app")
    }

    @MainActor static func icon(for permission: Permission) -> NSImage {
        switch permission {
        case .control:
            icon(ofFirstKnownType: [
                "com.apple.settings.PrivacySecurity.extension.privacy-autonomous-control",
                "com.apple.graphic-icon.accessibility",
            ])
        case .screenRecording:
            icon(ofApp: "Utilities/Screenshot.app")
        case .microphone:
            icon(ofFirstKnownType: ["com.apple.graphic-icon.microphone"])
        case .notifications:
            icon(ofFirstKnownType: ["com.apple.graphic-icon.notifications"])
        case .localNetwork:
            icon(ofFirstKnownType: [
                "com.apple.settings.PrivacySecurity.extension.privacy-localnetwork",
                "com.apple.graphic-icon.local-network",
            ])
        }
    }

    @MainActor private static func icon(ofApp path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: "/System/Applications/\(path)")
    }

    @MainActor private static func icon(ofFirstKnownType identifiers: [String]) -> NSImage {
        identifiers.lazy.compactMap { UTType($0) }.first.map(NSWorkspace.shared.icon(for:)) ?? systemSettings
    }
}
