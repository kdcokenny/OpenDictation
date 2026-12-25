import AppKit
import Foundation
import os.log

/// Detects when the app is running from a DMG or temporary location and offers to move it to Applications.
/// Based on the VibeMeter pattern (MIT licensed).
final class ApplicationMover {
    
    private static let logger = Logger.app(category: "ApplicationMover")
    
    // MARK: - Public API
    
    /// Checks if the app should be moved to Applications and offers to do so.
    /// Call this early in app launch (e.g., applicationDidFinishLaunching).
    /// - Returns: `true` if the moved copy is being launched and this one is about to quit.
    @MainActor
    static func checkAndOfferToMoveToApplications() -> Bool {
        // Skip if already in Applications
        guard !isInApplicationsFolder() else {
            logger.debug("App is already in Applications folder")
            return false
        }
        
        // Check if running from DMG or temporary location
        let runningFromDMG = isRunningFromDMG()
        let temporaryLocation = detectTemporaryLocation()
        
        if runningFromDMG {
            logger.info("App is running from DMG, offering to move to Applications")
            return showMoveDialog(message: "Open Dictation is running from a disk image. Move it to your Applications folder for the best experience.")
        } else if let location = temporaryLocation {
            logger.info("App is running from temporary location: \(location), offering to move")
            return showMoveDialog(message: "Open Dictation is running from your \(location) folder. Move it to Applications for the best experience.")
        }
        return false
    }
    
    // MARK: - Location Detection
    
    /// Returns true if the app is already in /Applications or ~/Applications.
    private static func isInApplicationsFolder() -> Bool {
        guard let bundlePath = Bundle.main.bundlePath as NSString? else { return false }
        let path = bundlePath as String
        
        // Check system Applications
        if path.hasPrefix("/Applications/") {
            return true
        }
        
        // Check user Applications
        let userApps = NSHomeDirectory() + "/Applications/"
        if path.hasPrefix(userApps) {
            return true
        }
        
        return false
    }
    
    /// Returns true if the app is running from a mounted DMG.
    private static func isRunningFromDMG() -> Bool {
        guard Bundle.main.bundlePath.hasPrefix("/Volumes/") else { return false }
        
        // Releases ship as a compressed, read-only image. Writable volumes are deliberately left alone.
        let values = try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey])
        return values?.volumeIsReadOnly == true
    }
    
    /// Detects if the app is running from a temporary location.
    /// Returns the location type if detected, nil otherwise.
    private static func detectTemporaryLocation() -> String? {
        let bundlePath = Bundle.main.bundlePath
        let home = NSHomeDirectory()
        let tempLocations: [(path: String, name: String)] = [
            (home + "/Downloads/", "Downloads"),
            (home + "/Desktop/", "Desktop"),
            (home + "/Documents/", "Documents"),
            ("/private/var/folders/", "temporary"),
            ("/tmp/", "temporary")
        ]
        
        for (path, name) in tempLocations where bundlePath.hasPrefix(path) {
            return name
        }
        
        return nil
    }
    
    // MARK: - Move Dialog
    
    @MainActor
    private static func showMoveDialog(message: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Move to Applications?"
        alert.informativeText = message
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        
        return alert.runModal() == .alertFirstButtonReturn && performMove()
    }
    
    // MARK: - Move Implementation
    
    @MainActor
    private static func performMove() -> Bool {
        let sourcePath = Bundle.main.bundlePath
        let appName = (sourcePath as NSString).lastPathComponent
        let destinationPath = "/Applications/" + appName
        let fileManager = FileManager.default
        
        // Check if app already exists at destination
        if fileManager.fileExists(atPath: destinationPath) {
            // Check if the destination app is running
            if isAppRunningAtPath(destinationPath) {
                showError("Open Dictation is already running from Applications. Please quit that instance first.")
                return false
            }
            
            // Offer to replace
            let replaceAlert = NSAlert()
            replaceAlert.alertStyle = .warning
            replaceAlert.messageText = "Replace Existing App?"
            replaceAlert.informativeText = "Open Dictation is already in Applications. Replace it with this copy?"
            replaceAlert.addButton(withTitle: "Replace")
            replaceAlert.addButton(withTitle: "Cancel")
            
            if replaceAlert.runModal() != .alertFirstButtonReturn {
                return false
            }
        }
        
        do {
            try installAppBundle(from: URL(fileURLWithPath: sourcePath), to: URL(fileURLWithPath: destinationPath))
            logger.info("Copied app to \(destinationPath)")
        } catch {
            logger.error("Failed to copy app: \(error.localizedDescription)")
            showError("Could not move the app to Applications. Please try dragging it manually.")
            return false
        }
        
        // Offer to relaunch
        offerRelaunch(newPath: destinationPath)
        return true
    }
    
    /// Finishes the copy before touching the destination, so a failed copy leaves an installed app intact.
    static func installAppBundle(from source: URL, to destination: URL) throws {
        let fileManager = FileManager.default
        let stagingDirectory = try fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: destination.deletingLastPathComponent(),
            create: true
        )
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let staged = stagingDirectory.appendingPathComponent(destination.lastPathComponent)
        try fileManager.copyItem(at: source, to: staged)
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: staged, options: .usingNewMetadataOnly)
        } else {
            try fileManager.moveItem(at: staged, to: destination)
        }
    }

    /// Checks if an app at the given path is currently running.
    private static func isAppRunningAtPath(_ path: String) -> Bool {
        let runningApps = NSWorkspace.shared.runningApplications
        return runningApps.contains { app in
            app.bundleURL?.path == path
        }
    }
    
    @MainActor
    private static func offerRelaunch(newPath: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "App Copied Successfully"
        alert.informativeText = "Open Dictation has been copied to Applications. You can delete the original copy. Would you like to relaunch it from Applications?"
        alert.addButton(withTitle: "Relaunch")
        alert.addButton(withTitle: "Quit")
        
        let response = alert.runModal()
        
        if response == .alertFirstButtonReturn {
            relaunchFromPath(newPath)
        } else {
            NSApp.terminate(nil)
        }
    }
    
    private static func relaunchFromPath(_ path: String) {
        // Use NSWorkspace to launch the new app with completion handler
        // This ensures we only terminate after the new instance successfully starts
        // Pattern used by Sindre Sorhus, Karabiner-Elements, NetNewsWire, etc.
        let appURL = URL(fileURLWithPath: path)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error = error {
                    logger.error("Failed to relaunch: \(error.localizedDescription)")
                    // Present error to user so they know what happened
                    showError(
                        "Failed to launch from new location. Please launch the app manually from Applications.",
                        title: "Relaunch Failed"
                    )
                }
                NSApp.terminate(nil)
            }
        }
    }
    
    @MainActor
    private static func showError(_ message: String, title: String = "Move Failed") {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
