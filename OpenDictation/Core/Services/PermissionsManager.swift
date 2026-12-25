import AppKit
import AVFoundation
import Combine
import os.log

/// Manages system permissions required by Open Dictation.
///
/// Handles checking and requesting Accessibility and Microphone permissions.
/// Uses DistributedNotificationCenter to detect permission changes in System Settings.
///
/// Key design principles (following Loop, iTerm2, VoiceInk, CodeLooper patterns):
/// - Reset stale TCC entries before requesting (Loop pattern for ad-hoc signed apps)
@MainActor
final class PermissionsManager {
    
    // MARK: - Constants
    
    private enum Keys {
        static let accessibilityPromptedVersion = "PermissionsManager_AccessibilityPromptedVersion"
    }
    
    // MARK: - Permission Status
    
    var isAccessibilityGranted: Bool { AXIsProcessTrusted() }
    var isMicrophoneGranted: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    
    let accessibilityDidUpdate = PassthroughSubject<Void, Never>()
    
    // MARK: - Private Properties
    
    private let logger = Logger.app(category: "PermissionsManager")
    private var accessibilityObserver: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?
    
    // MARK: - Public Methods
    
    /// Starts observing permission changes via DistributedNotificationCenter.
    ///
    /// This listens for the `com.apple.accessibility.api` notification which fires
    /// when ANY app's accessibility permission changes in System Settings.
    func startObserving() {
        guard accessibilityObserver == nil else { return }
        
        accessibilityObserver = Task { [weak self] in
            let notificationName = Notification.Name("com.apple.accessibility.api")
            let notifications = DistributedNotificationCenter.default().notifications(named: notificationName)
            
            for await _ in notifications {
                // Notification fires before state updates - add small delay
                // (Pattern from Loop, Squirrel, MonitorControl)
                try? await Task.sleep(for: .milliseconds(250))
                
                self?.accessibilityDidUpdate.send()
            }
        }
    }
    
    // MARK: - Launch-Time Permission Check
    
    /// If Accessibility is missing, polls until access is granted. Once per release build it also
    /// clears stale TCC entries (Loop pattern for ad-hoc signed apps), shows the system prompt and
    /// opens System Settings. Does not block launch.
    func checkAccessibilityOnLaunch() {
        if isAccessibilityGranted { return }
        
        pollForAccessibilityPermission()
        
        #if !DEBUG
        // Dictation works without Accessibility, so ask once per build and respect a refusal.
        // Debug rebuilds change the signature but not the build number, so they always ask.
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
            guard UserDefaults.standard.string(forKey: Keys.accessibilityPromptedVersion) != build else { return }
            UserDefaults.standard.set(build, forKey: Keys.accessibilityPromptedVersion)
        }
        #endif
        
        // Pattern from Loop (github.com/MrKai77/Loop).
        logger.info("Accessibility not granted - resetting TCC to clear any stale entries")
        resetAccessibility()
        
        // Call with prompt:true to REGISTER the app with TCC.
        // This is what actually makes the app appear in the Accessibility list.
        // We let the system show its native prompt instead of showing our own custom dialog first,
        // which prevents "triple popup" fatigue (System Prompt + Our Dialog + System Settings).
        //
        // Use the raw string value to avoid Swift 6 concurrency issues with the global constant
        // kAXTrustedCheckOptionPrompt's value is "AXTrustedCheckOptionPrompt"
        let promptOptions = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(promptOptions)
        
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        
        // Force our app to front so symbols appear on top
        NSApp.activate(ignoringOtherApps: true)
    }
    
    private func pollForAccessibilityPermission() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                // Check every 500ms (Pattern from Rectangle)
                try? await Task.sleep(for: .milliseconds(500))
                
                guard let self = self else { return }
                
                if self.isAccessibilityGranted {
                    self.accessibilityDidUpdate.send()
                    self.pollingTask = nil
                    return
                }
            }
        }
    }
    
    // MARK: - Microphone Permission
    
    /// Call this when the user actually tries to record, not on app launch.
    /// This follows Apple's guidance to request permissions in context.
    ///
    /// - Parameter completion: Called with `true` if granted, `false` if denied.
    func requestMicrophoneIfNeeded(completion: @escaping @MainActor (Bool) -> Void) {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        
        switch status {
        case .authorized:
            completion(true)
            
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    completion(granted)
                }
            }
            
        case .denied, .restricted:
            // End the session first. The alert blocks this call, and runs outside the main
            // queue's current job so the queue can still dismiss the panel behind it.
            completion(false)
            RunLoop.main.perform {
                MainActor.assumeIsolated { self.showMicrophonePermissionDeniedAlert() }
            }
            
        @unknown default:
            completion(false)
        }
    }
    
    // MARK: - Private Methods
    
    /// Asks first instead of opening System Settings on every denied request (CodeLooper pattern).
    private func showMicrophonePermissionDeniedAlert() {
        let alert = NSAlert()
        alert.messageText = "Microphone Access Required"
        alert.informativeText = "Open Dictation needs microphone access to transcribe your speech. Please enable it in System Settings."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }
    
    /// Resets accessibility permissions for this app's bundle ID.
    ///
    /// This is critical for ad-hoc signed apps (like Open Dictation distributed via GitHub).
    /// When the app is updated, the code signature changes, but macOS TCC database may still
    /// have the old entry. This creates a "stale" permission where:
    /// - System Settings shows the app as having permission (based on bundle ID)
    /// - But `AXIsProcessTrusted()` returns false (code signature doesn't match)
    ///
    /// Running `tccutil reset Accessibility <bundle-id>` clears all entries for this bundle ID,
    /// allowing the user to grant fresh permission that matches the current code signature.
    ///
    /// Pattern from Loop (github.com/MrKai77/Loop).
    private func resetAccessibility() {
        guard let bundleID = Bundle.main.bundleIdentifier else {
            logger.error("Missing bundle identifier")
            return
        }
        
        let tccutilPath = "/usr/bin/tccutil"
        let arguments = ["reset", "Accessibility", bundleID]
        
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tccutilPath)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            
            if process.terminationStatus == 0 {
                logger.info("Reset accessibility permissions for \(bundleID, privacy: .public)")
            } else {
                logger.error("tccutil reset failed with status \(process.terminationStatus, privacy: .public)")
            }
        } catch {
            logger.error("Failed to run tccutil: \(error.localizedDescription, privacy: .public)")
        }
    }
}
