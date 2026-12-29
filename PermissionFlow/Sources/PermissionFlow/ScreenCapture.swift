import AppKit

@MainActor
enum ScreenCapture {
    private static var isConfirmed = false
    private static var question: Task<Void, Never>?

    static var isAllowed: Bool {
        if isConfirmed || CGPreflightScreenCaptureAccess() { return true }
        if question == nil, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == SettingsWindows.settingsBundleID {
            question = Task {
                isConfirmed = await FreshProcess.mayCaptureTheScreen()
                try? await Task.sleep(for: .milliseconds(300))
                question = nil
            }
        }
        return false
    }
}
