import CoreGraphics
import ScreenCaptureKit

@MainActor
enum ScreenCapture {
    private static var hasAsked = false
    private static var isConfirmed = false
    private static var probe: Task<Void, Never>?

    static var isAllowed: Bool {
        if isConfirmed || CGPreflightScreenCaptureAccess() { return true }
        if hasAsked, probe == nil {
            probe = Task {
                isConfirmed = (try? await SCShareableContent.current) != nil
                probe = nil
            }
        }
        return false
    }

    static func ask() {
        CGRequestScreenCaptureAccess()
        hasAsked = true
    }
}
