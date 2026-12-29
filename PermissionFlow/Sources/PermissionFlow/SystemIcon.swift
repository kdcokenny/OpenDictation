import AppKit
import UniformTypeIdentifiers

enum SystemIcon {
    @MainActor static var systemSettings: NSImage {
        NSWorkspace.shared.icon(forFile: "/System/Applications/System Settings.app")
    }

    @MainActor static func icon(for permission: Permission) -> NSImage {
        let name = switch permission {
        case .control: "accessibility"
        case .screenRecording: "screen-recording"
        case .microphone: "microphone"
        }
        return UTType("com.apple.graphic-icon.\(name)").map(NSWorkspace.shared.icon(for:)) ?? systemSettings
    }
}
