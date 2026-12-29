import AppKit

struct SettingsWindows: Equatable {
    struct Window: Equatable {
        let number: Int
        let owner: String
        let layer: Int
        let frame: CGRect
    }

    static let settingsBundleID = "com.apple.systempreferences"

    let page: CGRect
    let others: [Window]

    init?(windows: [Window], settingsOwner: String) {
        let pages = windows.filter { $0.owner == settingsOwner && $0.layer == 0 }
        guard let page = pages.max(by: { $0.frame.height * $0.frame.width < $1.frame.height * $1.frame.width }) else { return nil }
        self.page = page.frame
        others = windows.filter { $0 != page }
    }

    @MainActor static func onScreen() -> SettingsWindows? {
        guard let settings = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[CFString: Any]] else { return nil }
        let windows = list.compactMap { entry -> Window? in
            guard let number = entry[kCGWindowNumber] as? Int,
                  let processID = entry[kCGWindowOwnerPID] as? pid_t,
                  let layer = entry[kCGWindowLayer] as? Int,
                  let bounds = entry[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            let owner = processID == settings.processIdentifier
                ? settingsBundleID
                : NSRunningApplication(processIdentifier: processID)?.bundleIdentifier ?? entry[kCGWindowOwnerName] as? String ?? ""
            return Window(number: number, owner: owner, layer: layer, frame: frame)
        }
        return SettingsWindows(windows: windows, settingsOwner: settingsBundleID)
    }
}
