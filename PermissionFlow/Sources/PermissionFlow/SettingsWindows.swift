import AppKit

struct SettingsWindows: Equatable {
    struct Window: Equatable {
        let number: Int
        let owner: String
        let layer: Int
        let frame: CGRect
    }

    static let settingsBundleID = "com.apple.systempreferences"
    private static let owners: Set = [
        settingsBundleID, "com.apple.settings.PrivacySecurity.extension", "com.apple.SecurityAgent",
        "com.apple.LocalAuthentication.UIAgent", "com.apple.LocalAuthenticationRemoteService"
    ]
    private static let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
    private static let filePickerLayer = Int(CGWindowLevelForKey(.modalPanelWindow))
    private static let timeToQuit = 3.0

    let page: CGRect
    private let above: [Window]

    init?(windows: [Window]) {
        let family = windows.filter { Self.owners.contains($0.owner) }
        guard let page = family.last(where: { $0.owner == Self.settingsBundleID && $0.layer == 0 }) else { return nil }
        self.page = page.frame
        above = family.filter { $0 != page && $0.frame.intersects(page.frame) }
    }

    var occupied: CGRect {
        guard let front = above.first, front.layer != Self.menuLayer else { return page }
        let both = page.union(front.frame)
        return CGRect(x: both.minX, y: page.minY, width: both.width, height: page.height)
    }

    func scene(isAllowed: Bool) -> Scene {
        guard let front = above.first else { return .list }
        let moment: Step.Moment = switch front.layer {
        case Self.menuLayer: .menu
        case Self.filePickerLayer: .filePicker
        default: isAllowed ? .dialogOnceAllowed : .dialog
        }
        return Scene(moment: moment, windows: above.map(\.number), height: Int(front.frame.height))
    }

    @MainActor static func closeWithTheirOldList() async {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID)
        running.forEach { $0.terminate() }
        let deadline = Date.now + timeToQuit
        while !running.allSatisfy(\.isTerminated), .now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @MainActor static func onScreen() -> SettingsWindows? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[CFString: Any]] else { return nil }
        return SettingsWindows(windows: list.compactMap { entry in
            guard let number = entry[kCGWindowNumber] as? Int,
                  let processID = entry[kCGWindowOwnerPID] as? pid_t,
                  let owner = NSRunningApplication(processIdentifier: processID)?.bundleIdentifier,
                  let layer = entry[kCGWindowLayer] as? Int,
                  let bounds = entry[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Window(number: number, owner: owner, layer: layer, frame: frame)
        })
    }
}
