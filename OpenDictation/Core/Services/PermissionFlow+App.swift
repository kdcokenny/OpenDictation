import Foundation
import PermissionFlow

extension PermissionFlow {
    static let app = PermissionFlow(content: .app)

    func showOncePerBuild(
        _ build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
        defaults: UserDefaults = .standard
    ) {
        let shownForBuild = "PermissionPageShownForBuild"
        guard !isComplete, defaults.string(forKey: shownForBuild) != build else { return }
        defaults.set(build, forKey: shownForBuild)
        show()
    }
}

extension FlowContent {
    static var app: FlowContent {
        let name = Bundle.main.nameInSystemSettings
        return FlowContent(
            subtitle: "Allow both in System Settings to dictate anywhere on your Mac.",
            rows: [
                Row(.control, purpose: "Let \(name) paste at your cursor and cancel with Escape."),
                Row(.microphone, purpose: "Let \(name) hear you while you dictate.")
            ],
            disclosure: "\(name) turns speech into text on this Mac. With a cloud service, your audio goes to the one you choose.",
            learnMore: URL(string: "https://github.com/kdcokenny/OpenDictation#readme")!
        )
    }
}
