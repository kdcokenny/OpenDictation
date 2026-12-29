import Foundation
import UserNotifications

enum Notifications {
    static let settings = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")"

    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    }

    static var decision: Decision {
        guard let center else { return .undecided }
        let answer = Answer<UNAuthorizationStatus>()
        center.getNotificationSettings { answer.give($0.authorizationStatus) }
        return switch answer.wait() {
        case .notDetermined: .undecided
        case .denied: .denied
        default: .allowed
        }
    }

    static func ask() async {
        _ = try? await center?.requestAuthorization(options: [.alert, .sound, .badge])
    }
}
