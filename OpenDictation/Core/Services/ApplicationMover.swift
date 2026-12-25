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
            return showMoveDialog(reason: .dmg)
        } else if let location = temporaryLocation {
            logger.info("App is running from temporary location: \(location), offering to move")
            return showMoveDialog(reason: .temporaryLocation(location))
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
        let bundlePath = Bundle.main.bundlePath
        
        // First check: path starts with /Volumes/ (quick heuristic)
        guard bundlePath.hasPrefix("/Volumes/") else { return false }
        
        // Second check: use statfs to check filesystem type
        var stat = statfs()
        guard statfs(bundlePath, &stat) == 0 else { return false }
        
        // Get filesystem type name
        let fsTypeName = withUnsafePointer(to: &stat.f_fstypename) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { cPtr in
                String(cString: cPtr)
            }
        }
        
        // DMGs are typically mounted as "hfs" or "apfs"
        // To be sure it's a DMG (not a regular volume), check with hdiutil
        if fsTypeName == "hfs" || fsTypeName == "apfs" {
            return verifyDMGWithHdiutil(path: bundlePath)
        }
        
        return false
    }
    
    /// Uses hdiutil to verify if the path is on a DMG.
    private static func verifyDMGWithHdiutil(path: String) -> Bool {
        // Extract volume path from bundle path (e.g., /Volumes/Open Dictation)
        let components = path.components(separatedBy: "/")
        guard components.count >= 3, components[1] == "Volumes" else { return false }
        let volumePath = "/" + components[1] + "/" + components[2]
        
        // Run hdiutil info -plist and check if our volume is listed
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["info", "-plist"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            // Read before waiting. hdiutil can't exit while its output fills the pipe.
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let images = plist["images"] as? [[String: Any]] else {
                return false
            }
            
            // Check if any mounted image contains our volume
            for image in images {
                if let entities = image["system-entities"] as? [[String: Any]] {
                    for entity in entities {
                        if let mountPoint = entity["mount-point"] as? String,
                           mountPoint == volumePath {
                            return true
                        }
                    }
                }
            }
        } catch {
            logger.warning("Failed to run hdiutil: \(error.localizedDescription)")
            // Fall back to path-based detection
            return path.hasPrefix("/Volumes/")
        }
        
        return false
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
    
    private enum MoveReason {
        case dmg
        case temporaryLocation(String)
    }
    
    @MainActor
    private static func showMoveDialog(reason: MoveReason) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.icon = NSApp.applicationIconImage
        
        switch reason {
        case .dmg:
            alert.messageText = "Move to Applications?"
            alert.informativeText = "Open Dictation is running from a disk image. Move it to your Applications folder for the best experience."
        case .temporaryLocation(let location):
            alert.messageText = "Move to Applications?"
            alert.informativeText = "Open Dictation is running from your \(location) folder. Move it to Applications for the best experience."
        }
        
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
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = "Relaunch Failed"
                    alert.informativeText = "Failed to launch from new location. Please launch the app manually from Applications."
                    alert.runModal()
                    NSApp.terminate(nil)
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }
    
    @MainActor
    private static func showError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Move Failed"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
