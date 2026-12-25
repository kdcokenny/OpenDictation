import SwiftUI

/// Main SwiftUI view for the notch-based dictation UI.
///
/// Follows Apple's Dynamic Island / NotchDrop pattern:
/// - Shape layer (Layer 0): Black notch shape with explicit frame, always visible
/// - Content layer (Layer 1): Content overlay with transition, only when expanded
/// - Shape and content are separate concerns, animate independently
///
/// Layout (expanded recording state):
/// ```
/// ┌─────────────────────────────────────────────────────────────────────────┐
/// │ [Mic Icon]      ████████ HARDWARE NOTCH ████████         [Waveform]     │
/// │   14px                    ~180px                            14px        │
/// │   +6px padding                                              +6px padding│
/// └─────────────────────────────────────────────────────────────────────────┘
///     35px                                                        35px
/// ```
struct NotchDictationView: View {

    @ObservedObject var viewModel: NotchViewModel

    // MARK: - Constants

    /// Icon size for SF Symbols (matches waveform totalHeight).
    private let iconSize: CGFloat = 14

    /// Horizontal shake (3 cycles, dampening), spread evenly over 0.4 seconds.
    private static let shakeOffsets: [CGFloat] = [-8, 8, -6, 6, -4, 4, 0]

    /// Each increase plays the shake once.
    @State private var shakeCount = 0

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .top) {
            notchShape
            
            notchContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .keyframeAnimator(initialValue: CGFloat(0), trigger: shakeCount) { view, offset in
            // Unlike offset(x:), this keeps fractions of a pixel, so the shake stays smooth.
            view.transformEffect(CGAffineTransform(translationX: offset, y: 0))
        } keyframes: { _ in
            KeyframeTrack {
                for offset in Self.shakeOffsets {
                    LinearKeyframe(offset, duration: 0.4 / Double(Self.shakeOffsets.count))
                }
            }
        }
        .onChange(of: viewModel.visualState) { _, newState in
            if newState == .empty || newState == .error {
                shakeCount += 1
            }
        }
    }

    // MARK: - Layer 0: Notch Shape (Pure Chrome)
    
    private var notchShape: some View {
        Rectangle()
            .fill(Color.black)
            .mask {
                NotchShape(
                    topCornerRadius: 6,
                    bottomCornerRadius: viewModel.isExpanded ? 24 : 14
                )
            }
            .frame(
                width: viewModel.notchShapeWidth,
                height: viewModel.hardwareNotchSize.height
            )
    }

    // MARK: - Layer 1: Notch Content (Overlay)
    
    /// Each content piece manages its own edge padding.
    @ViewBuilder
    private var notchContent: some View {
        if viewModel.isExpanded {
            HStack(spacing: 0) {
                leftContent
                    .padding(.leading, 6)  // Clear left ear
                    .frame(
                        width: NotchViewModel.expansionWidth,
                        height: viewModel.hardwareNotchSize.height,
                        alignment: .center
                    )
                
                // Center spacer - exactly hardware notch width (no padding)
                Spacer()
                    .frame(width: viewModel.hardwareNotchSize.width)
                
                rightContent
                    .padding(.trailing, 6)  // Clear right ear
                    .frame(
                        width: NotchViewModel.expansionWidth,
                        height: viewModel.hardwareNotchSize.height,
                        alignment: .center
                    )
            }
            .frame(height: viewModel.hardwareNotchSize.height, alignment: .center)
            .transition(
                .scale(scale: 0.6, anchor: .top)
                .combined(with: .opacity)
            )
        }
    }

    // MARK: - Left Content (Context-Aware Icon)
    
    /// Icon indicating dictation context - uses ContextCategory SF symbols.
    private var leftContent: some View {
        Image(systemName: viewModel.currentContext.category.sfSymbol)
            .font(.system(size: iconSize, weight: .regular))
            .foregroundStyle(.white)
    }

    // MARK: - Right Content (Waveform)
    
    private var rightContent: some View {
        NotchWaveformView(
            audioLevel: viewModel.audioLevel,
            state: viewModel.visualState
        )
    }
}

// MARK: - Preview

#Preview("Recording - Expanded") {
    let vm = NotchViewModel(hardwareNotchSize: CGSize(width: 180, height: 37))
    vm.isExpanded = true
    vm.visualState = .recording
    vm.audioLevel = 0.4

    return NotchDictationView(viewModel: vm)
        .frame(width: 500, height: 60)
        .background(Color.gray.opacity(0.3))
}

#Preview("Processing - Expanded") {
    let vm = NotchViewModel(hardwareNotchSize: CGSize(width: 180, height: 37))
    vm.isExpanded = true
    vm.visualState = .processing

    return NotchDictationView(viewModel: vm)
        .frame(width: 500, height: 60)
        .background(Color.gray.opacity(0.3))
}

#Preview("Collapsed") {
    let vm = NotchViewModel(hardwareNotchSize: CGSize(width: 180, height: 37))
    vm.isExpanded = false
    vm.visualState = .recording

    return NotchDictationView(viewModel: vm)
        .frame(width: 500, height: 60)
        .background(Color.gray.opacity(0.3))
}
