import SwiftUI

@main
struct OpenDictationApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        // No window group - this is a menu bar only app
        // AppDelegate owns the Settings window. The scene exists because App needs one.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.openSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}
