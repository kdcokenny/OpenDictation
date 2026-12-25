import SwiftUI
import Combine

/// Visual state for the notch dictation view.
enum NotchVisualState: Equatable {
    case recording
    case processing
    case success
    case copiedToClipboard
    case error
    case empty
}

/// Observable state for the notch dictation panel.
///
/// Follows Apple's Dynamic Island pattern:
/// - Shape and content are separate concerns
/// - Hardware notch size is the raw value, no computed padding
/// - Animations triggered via withAnimation blocks
@MainActor
final class NotchViewModel: ObservableObject {
    
    // MARK: - Published Properties
    
    /// Current visual state of the dictation UI.
    @Published var visualState: NotchVisualState = .recording
    
    /// Whether the notch panel is expanded (visible).
    @Published var isExpanded: Bool = false
    
    /// Current audio level (0.0 to 1.0) from RecordingService for waveform visualization.
    @Published var audioLevel: Float = 0
    
    /// The context profile for this dictation session (captured at hotkey press).
    @Published var currentContext: ContextProfile = .prose
    
    // MARK: - Hardware Notch Size
    
    /// The raw hardware notch size from the screen (no padding added).
    let hardwareNotchSize: CGSize
    
    // MARK: - Constants (Boring Notch values)
    
    /// Expansion width on each side of the notch.
    /// Based on content needs: 16px icon + 6px ear clearance + padding ≈ 35px
    static let expansionWidth: CGFloat = 35
    
    /// Width of the ear curve on each side, the same as the shape's top corner radius.
    static let earRadius: CGFloat = 6
    
    // MARK: - Computed Properties
    
    /// Total width of the notch shape (hardware notch + ears + expansions if expanded).
    var notchShapeWidth: CGFloat {
        let earWidth = Self.earRadius * 2  // Space for both ear curves
        let expansionWidth = isExpanded ? Self.expansionWidth * 2 : 0
        return hardwareNotchSize.width + earWidth + expansionWidth
    }
    
    // MARK: - Initialization
    
    init(hardwareNotchSize: CGSize) {
        self.hardwareNotchSize = hardwareNotchSize
    }
    
    // MARK: - Methods
    
    /// Expands the notch panel with animation (Apple Dynamic Island pattern).
    func expand() {
        // Shape expands with bouncy spring
        withAnimation(.spring(.bouncy(duration: 0.4, extraBounce: 0.1))) {
            self.isExpanded = true
        }
    }
    
    /// Collapses the notch panel with animation (Apple pattern: fast dismissal).
    func collapse() {
        // Content and shape collapse together, slightly faster than expand
        withAnimation(.easeOut(duration: 0.3)) {
            self.isExpanded = false
        }
    }
}
