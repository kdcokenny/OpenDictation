import Foundation
import Combine
import os.log

/// All possible states of the dictation flow.
enum DictationState: Equatable {
    case idle
    case recording
    case processing
    case success
    case copiedToClipboard  // Text copied but not inserted (not in text field)
    case error(message: String)
    case empty
    case cancelled

    /// Whether Escape can still cancel the dictation.
    var isCancellable: Bool {
        self == .recording || self == .processing
    }
}

/// Events that trigger state transitions.
enum DictationEvent {
    case hotkeyPressed(context: ContextProfile)
    case transcriptionStarted(sessionID: UUID)
    case transcriptionCompleted(sessionID: UUID, text: String)
    case transcriptionFailed(sessionID: UUID, error: String)
    case escapePressed
    case dismissCompleted
    case forceReset  // System-level interruption (display changes, sleep, etc.) - bypasses normal flow
}

/// Moves one dictation at a time through its states and calls back for the work each step needs.
///
/// State transitions:
/// - `idle` → `recording` (hotkey)
/// - `recording` → `processing` (stop recording, if slow transcription)
/// - `recording` → `success`/`error`/`empty` (fast-path, <0.5s transcription)
/// - `recording` → `cancelled` (escape)
/// - `processing` → `success`/`error`/`empty` (transcription result)
/// - `processing` → `cancelled` (escape)
/// - `success`/`error`/`empty`/`cancelled` → `idle` (dismiss completed)
/// - `*` → `idle` (force reset - for system interruptions)
final class DictationStateMachine {
    
    // MARK: - Logger
    
    private let logger = Logger.app(category: "StateMachine")
    
    // MARK: - Published State
    
    @Published private(set) var state: DictationState = .idle

    /// Identifies the current dictation so delayed work cannot affect a newer session.
    private(set) var activeSessionID: UUID?

    /// Prevents repeated key events from stopping the same recording more than once.
    private(set) var isStopRequested = false
    
    /// The context profile captured at hotkey press (persists across states)
    private(set) var currentContext: ContextProfile = .prose
    
    // MARK: - Callbacks
    
    /// Called when recording should start
    var onStartRecording: ((UUID) -> Void)?
    
    /// Called when recording should stop and transcription begin
    var onStopRecording: ((UUID) -> Void)?
    
    /// Called when the operation should be cancelled
    var onCancel: ((UUID) -> Void)?
    
    /// Called when the panel should be shown
    var onShowPanel: ((UUID) -> Void)?
    
    /// Called when the panel should be hidden
    var onHidePanel: (() -> Void)?
    
    /// Called when text should be delivered to the user.
    var onInsertText: ((String) -> TextDeliveryResult)?
    
    // MARK: - Event Handling
    
    /// Process an event and transition to the appropriate state.
    func send(_ event: DictationEvent) {
        let previousState = state
        
        switch (state, event) {
            
        // MARK: From Idle
        case (.idle, .hotkeyPressed(let context)):
            let sessionID = UUID()
            activeSessionID = sessionID
            isStopRequested = false
            currentContext = context
            state = .recording
            onShowPanel?(sessionID)
            onStartRecording?(sessionID)
            
        // MARK: From Recording
        case (.recording, .hotkeyPressed(let context)):
            requestStop(context: context)
            
        case (.recording, .transcriptionStarted(let sessionID))
            where sessionID == activeSessionID:
            // Transcription has started, show processing state
            state = .processing
            
        case (.recording, .transcriptionCompleted(let sessionID, let text))
            where sessionID == activeSessionID:
            deliverTranscription(text)
            
        case (.recording, .transcriptionFailed(let sessionID, let error))
            where sessionID == activeSessionID:
            state = .error(message: error)
            onHidePanel?()
            
        case (.recording, .escapePressed):
            state = .cancelled
            if let sessionID = activeSessionID {
                onCancel?(sessionID)
            }
            onHidePanel?()
            
        // MARK: From Processing
        case (.processing, .transcriptionCompleted(let sessionID, let text))
            where sessionID == activeSessionID:
            deliverTranscription(text)
            
        case (.processing, .transcriptionFailed(let sessionID, let error))
            where sessionID == activeSessionID:
            state = .error(message: error)
            onHidePanel?()
            
        case (.processing, .escapePressed):
            state = .cancelled
            if let sessionID = activeSessionID {
                onCancel?(sessionID)
            }
            onHidePanel?()
            
        // MARK: From Terminal States
        case (.success, .dismissCompleted),
             (.copiedToClipboard, .dismissCompleted),
             (.error(_), .dismissCompleted),
             (.empty, .dismissCompleted),
             (.cancelled, .dismissCompleted):
            state = .idle
            activeSessionID = nil
            isStopRequested = false
            
        // MARK: Force Reset (System Interruptions)
        case (_, .forceReset):
            // Emergency reset from ANY state (display changes, system sleep, etc.)
            // Bypasses normal state flow and callbacks
            state = .idle
            activeSessionID = nil
            isStopRequested = false
            
        // MARK: Invalid Transitions (Ignored)
        default:
            logger.debug("Ignored event \(String(describing: event)) in state \(String(describing: self.state))")
            return
        }
        
        if state != previousState {
            logger.debug("\(String(describing: previousState)) → \(String(describing: self.state))")
        }
    }
    
    // MARK: - Private Helpers
    
    private func requestStop(context: ContextProfile) {
        guard !isStopRequested, let sessionID = activeSessionID else { return }

        // The transcription uses the app that is in front when dictation ends.
        currentContext = context
        isStopRequested = true

        onStopRecording?(sessionID)
    }
    
    private func deliverTranscription(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            state = .empty
            // Empty result - shake animation, no text insertion
        } else {
            switch onInsertText?(trimmed) ?? .failed("Text delivery unavailable.") {
            case .inserted:
                state = .success
            case .copiedOnly:
                state = .copiedToClipboard
            case .failed(let message):
                state = .error(message: message)
            }
        }
        
        // Panel handles its own dismiss animation based on state
        onHidePanel?()
    }
}
