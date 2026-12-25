import Foundation
import Combine
import os.log

enum DictationState: Equatable {
    case idle
    case recording
    case processing
    case success
    case copiedToClipboard  // Accessibility permission missing: text copied, not pasted
    case error(message: String)
    case empty
    case cancelled

    /// Whether Escape can still cancel the dictation.
    var isCancellable: Bool {
        self == .recording || self == .processing
    }
}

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
/// - `recording` → `success`/`copiedToClipboard`/`error`/`empty` (result arrives before `transcriptionStarted`)
/// - `recording` → `cancelled` (escape)
/// - `processing` → `success`/`copiedToClipboard`/`error`/`empty` (transcription result)
/// - `processing` → `cancelled` (escape)
/// - `success`/`copiedToClipboard`/`error`/`empty`/`cancelled` → `idle` (dismiss completed)
/// - `*` → `idle` (force reset - for system interruptions)
final class DictationStateMachine {
    
    private let logger = Logger.app(category: "StateMachine")
    
    // MARK: - Published State
    
    @Published private(set) var state: DictationState = .idle

    /// Identifies the current dictation so delayed work cannot affect a newer session.
    private(set) var activeSessionID: UUID?

    /// Prevents repeated key events from stopping the same recording more than once.
    private(set) var isStopRequested = false
    
    private(set) var currentContext: ContextProfile = .prose
    
    // MARK: - Callbacks
    
    var onStartRecording: ((UUID) -> Void)?
    
    /// Called when recording should stop and transcription begin
    var onStopRecording: ((UUID) -> Void)?
    
    var onCancel: ((UUID) -> Void)?
    
    var onShowPanel: ((UUID) -> Void)?
    
    var onHidePanel: (() -> Void)?
    
    /// Delivers the text and reports whether it was pasted, only copied, or failed.
    var onInsertText: ((String) -> TextDeliveryResult)?
    
    // MARK: - Event Handling
    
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
