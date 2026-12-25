import AppKit

/// A borderless panel configured to overlay the notch area.
/// Uses production-proven pattern from DynamicNotchKit, KeyboardCowboy, and other overlay apps.
final class NotchWindow: NSPanel {
    
    // MARK: - Constants
    
    /// Render delay to avoid glitches on first display.
    /// Discovered by NotchDrop as critical for correct rendering.
    static let renderDelay: TimeInterval = 0.1
    
    /// Collection behavior for system integration.
    static let overlayBehavior: NSWindow.CollectionBehavior = [
        .fullScreenAuxiliary,   // Work with fullscreen apps
        .stationary,            // Don't move with Space switches
        .canJoinAllSpaces,      // Appear on all Spaces
        .ignoresCycle           // Skip in Cmd+` window cycling
    ]
    
    // MARK: - Initialization
    
    init(screen: NSScreen) {
        let screenFrame = screen.frame
        let notchHeight = screen.safeAreaInsets.top
        
        let windowFrame = CGRect(
            x: screenFrame.minX,
            y: screenFrame.maxY - notchHeight,
            width: screenFrame.width,
            height: notchHeight
        )
        
        super.init(
            contentRect: windowFrame,
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        configureWindow()
    }
    
    // MARK: - NSWindow Overrides
    
    /// Never become key window - prevents focus stealing (Apple system UI pattern).
    override var canBecomeKey: Bool { false }
    
    /// Never become main window - prevents focus stealing (Apple system UI pattern).
    override var canBecomeMain: Bool { false }
    
    // MARK: - Private Configuration
    
    private func configureWindow() {
        // Floating panel behavior (Apple system UI pattern)
        isFloatingPanel = true
        
        // Window level - .screenSaver (1000) for guaranteed visibility over fullscreen apps.
        level = .screenSaver
        
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        
        collectionBehavior = Self.overlayBehavior
        
        hidesOnDeactivate = false
        
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
    }
}
