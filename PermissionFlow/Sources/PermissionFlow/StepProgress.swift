struct StepProgress: Equatable {
    let steps: [Step]
    private(set) var current = 0
    private(set) var hasReachedEnd = false
    private var scene = Scene(moment: .list, window: nil)

    init(steps: [Step]) {
        self.steps = steps
    }

    mutating func observe(_ settings: SettingsWindows) {
        guard settings.scene != scene else { return }
        let isAnotherDialog = settings.scene.moment == scene.moment
        scene = settings.scene
        if scene.moment == .list {
            current = steps.firstIndex { $0.moment == .list } ?? current
        } else if let next = steps.indices.first(where: {
            (isAnotherDialog ? $0 > current : $0 >= current) && steps[$0].moment == scene.moment
        }) {
            current = next
            hasReachedEnd = next == steps.indices.last
        }
    }
}

struct Scene: Equatable {
    let moment: Step.Moment
    let window: Int?
}

extension SettingsWindows {
    private static let popUpMenuLayer = 101
    private static let authenticators: Set<String> = [
        "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent", "com.apple.LocalAuthenticationRemoteService"
    ]
    private static let filePicker = "com.apple.appkit.xpc.openAndSavePanelService"

    var scene: Scene {
        if others.contains(where: { Self.authenticators.contains($0.owner) }) { return Scene(moment: .authentication, window: nil) }
        if others.contains(where: { $0.owner == Self.filePicker }) { return Scene(moment: .filePicker, window: nil) }
        let settings = others.filter { $0.owner == Self.settingsBundleID && page.intersects($0.frame) }
        if settings.contains(where: { $0.layer == Self.popUpMenuLayer }) { return Scene(moment: .menu, window: nil) }
        guard let dialog = settings.first(where: { $0.layer == 0 }) else { return Scene(moment: .list, window: nil) }
        return Scene(moment: .dialog, window: dialog.number)
    }
}
