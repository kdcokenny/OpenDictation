import Foundation

struct Guides {
    let words: SystemWords
    let version: OperatingSystemVersion

    static let running = Guides(words: .running, version: ProcessInfo.processInfo.operatingSystemVersion)

    func guide(for permission: Permission) -> Guide {
        Guide(
            permission: permission,
            title: title(of: permission),
            page: page(of: permission),
            steps: hasProtectionOverride ? stepsWithAddMenu(for: permission) : stepsWithSwitch(for: permission)
        )
    }

    func title(of permission: Permission) -> String {
        switch permission {
        case .control where version.majorVersion >= 27: "Device Control and Data Access"
        case .control: words[.init(key: "ACCESSIBILITY", english: "Accessibility")]
        case .screenRecording: words[.init(key: "SCREEN_CAPTURE", english: "Screen Recording")]
        case .microphone: words[.init(key: "MICROPHONE", english: "Microphone")]
        }
    }

    var hasProtectionOverride: Bool {
        (version.majorVersion, version.minorVersion) >= (27, 3)
    }

    private func page(of permission: Permission) -> URL {
        let anchor = switch permission {
        case .control: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        case .microphone: "Privacy_Microphone"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    private func stepsWithAddMenu(for permission: Permission) -> [Step] {
        switch permission {
        case .control:
            [
                Step(.list, "Click ", .name("+"), " below the app list"),
                Step(.menu, "Choose ", .app, " under ", name("ACCESSIBILITY_ADD_MENU_RECENTLY_REQUESTED", "Recently Requested", keepsTogether: true)),
                Step(.dialog, "Click ", name("ACCESSIBILITY_ADD_BYPASS", "Override System Protections")),
                Step(
                    .grownDialog, "Read and click ", .name("OK"), " for each warning, then click ",
                    name("ACCESSIBILITY_BYPASS_ALLOW", "Allow System & App Protection Override")
                ),
                Step(
                    .dialog, "Use ", .name("Touch ID"), ", or click ", name("USE_PASSWORD", "Use Password…"),
                    ", enter your password and click ", name("system.preferences", "Modify Settings")
                )
            ]
        case .screenRecording:
            [
                Step(.list, "Click ", .name("+"), " below the \(words[.init(key: "SCREENANDAUDIOCAPTURE", english: "Screen & System Audio Recording")]) list"),
                Step(.dialog, "If prompted, use ", .name("Touch ID"), " or enter your password"),
                Step(.filePicker, "Drag ", .app, " into the file list"),
                Step(.filePicker, "Click ", name("ADD", "Add")),
                Step(.dialogOnceAllowed, "Click ", name("QUIT_LATER", "Later"), " to return to setup")
            ]
        case .microphone:
            [Step(.list, "Turn on ", .app)]
        }
    }

    private func stepsWithSwitch(for permission: Permission) -> [Step] {
        let turnOn = Step(.list, "Turn on ", .app)
        let authenticate = Step(
            .dialog, "Use ", .name("Touch ID"), ", or enter your password and click ", name("system.preferences", "Modify Settings")
        )
        return switch permission {
        case .control: [turnOn, authenticate]
        case .screenRecording: [turnOn, authenticate, Step(.dialogOnceAllowed, "Click ", name("QUIT_LATER", "Later"), " to return to setup")]
        case .microphone: [turnOn]
        }
    }

    private func name(_ key: String, _ english: String, keepsTogether: Bool = false) -> Step.Part {
        let word = words[.init(key: key, english: english)]
        return .name(keepsTogether ? word.replacing(" ", with: "\u{00A0}") : word)
    }
}
