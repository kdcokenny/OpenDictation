import Foundation
import Sparkle

/// Minimal Sparkle updater wrapper following the pattern used by top macOS apps
/// (Whisky, QuickRecorder, HuggingFace chat-macOS, etc.)
@MainActor
final class UpdateService: ObservableObject {
    static let shared = UpdateService()
    
    private let controller: SPUStandardUpdaterController
    
    var updater: SPUUpdater { controller.updater }
    
    @Published var canCheckForUpdates = false
    
    private init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        
        // Disable automatic update checks in debug builds (IINA+ pattern)
        // Manual "Check for Updates" still works from the menu
        #if DEBUG
        controller.updater.automaticallyChecksForUpdates = false
        #endif
        
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }
    
    func checkForUpdates() {
        controller.updater.checkForUpdates()
    }
}
