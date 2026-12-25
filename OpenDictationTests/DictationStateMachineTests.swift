import XCTest
@testable import OpenDictation

@MainActor
final class DictationStateMachineTests: XCTestCase {
    
    private var sut: DictationStateMachine!
    
    override func setUp() {
        super.setUp()
        sut = DictationStateMachine()
    }
    
    override func tearDown() {
        sut = nil
        super.tearDown()
    }
    
    // MARK: - Happy Path Transitions
    
    func testIdleToRecordingFlow() throws {
        // Given
        var shownSessionIDs: [UUID] = []
        var startedSessionIDs: [UUID] = []
        sut.onShowPanel = { shownSessionIDs.append($0) }
        sut.onStartRecording = { startedSessionIDs.append($0) }
        
        // When
        sut.send(.hotkeyPressed(context: .prose))
        
        // Then
        XCTAssertEqual(sut.state, .recording)
        XCTAssertEqual(sut.currentContext, .prose)
        let sessionID = try requireActiveSessionID()
        XCTAssertEqual(shownSessionIDs, [sessionID])
        XCTAssertEqual(startedSessionIDs, [sessionID])
    }
    
    func testRecordingToProcessingFlow() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        
        // When
        sut.send(.transcriptionStarted(sessionID: sessionID))
        
        // Then
        XCTAssertEqual(sut.state, .processing)
    }
    
    func testProcessingToSuccessFlow() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        sut.send(.transcriptionStarted(sessionID: sessionID))
        
        var hideCount = 0
        var insertedTexts: [String] = []
        sut.onHidePanel = { hideCount += 1 }
        sut.onInsertText = {
            insertedTexts.append($0)
            return .inserted
        }
        
        // When
        sut.send(.transcriptionCompleted(sessionID: sessionID, text: " Hello world\n"))
        
        // Then
        XCTAssertEqual(sut.state, .success)
        XCTAssertEqual(insertedTexts, ["Hello world"])
        XCTAssertEqual(hideCount, 1)
    }
    
    // MARK: - Cancellation & ESC Flow
    
    func testCancelDuringRecording() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        var cancelledSessionIDs: [UUID] = []
        var hideCount = 0
        sut.onCancel = { cancelledSessionIDs.append($0) }
        sut.onHidePanel = { hideCount += 1 }
        
        // When
        sut.send(.escapePressed)
        
        // Then
        XCTAssertEqual(sut.state, .cancelled)
        XCTAssertEqual(cancelledSessionIDs, [sessionID])
        XCTAssertEqual(hideCount, 1)
    }
    
    func testCancelDuringProcessing() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        sut.send(.transcriptionStarted(sessionID: sessionID))
        var cancelledSessionIDs: [UUID] = []
        var hideCount = 0
        sut.onCancel = { cancelledSessionIDs.append($0) }
        sut.onHidePanel = { hideCount += 1 }
        
        // When
        sut.send(.escapePressed)
        
        // Then
        XCTAssertEqual(sut.state, .cancelled)
        XCTAssertEqual(cancelledSessionIDs, [sessionID])
        XCTAssertEqual(hideCount, 1)
    }
    
    // MARK: - Terminal to Idle
    
    func testTerminalStatesReturnToIdleAfterDismiss() throws {
        let cases: [(state: DictationState, delivery: TextDeliveryResult, event: (UUID) -> DictationEvent)] = [
            (.success, .inserted, { .transcriptionCompleted(sessionID: $0, text: "test") }),
            (.copiedToClipboard, .copiedOnly, { .transcriptionCompleted(sessionID: $0, text: "test") }),
            (.error(message: "error"), .inserted, { .transcriptionFailed(sessionID: $0, error: "error") }),
            (.empty, .inserted, { .transcriptionCompleted(sessionID: $0, text: " ") }),
            (.cancelled, .inserted, { _ in .escapePressed })
        ]

        for (state, delivery, event) in cases {
            sut = DictationStateMachine()
            sut.onInsertText = { _ in delivery }
            sut.send(.hotkeyPressed(context: .prose))
            sut.send(event(try requireActiveSessionID()))
            XCTAssertEqual(sut.state, state)
            
            // When
            sut.send(.dismissCompleted)
            
            // Then
            XCTAssertEqual(sut.state, .idle, "Failed to return to idle from \(state)")
            XCTAssertNil(sut.activeSessionID)
        }
    }
    
    // MARK: - Force Reset
    
    func testForceResetFromRecording() {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        
        // When
        sut.send(.forceReset)
        
        // Then
        XCTAssertEqual(sut.state, .idle)
        XCTAssertNil(sut.activeSessionID)
    }
    
    // MARK: - Error Handling
    
    func testTranscriptionFailure() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        var hideCount = 0
        sut.onHidePanel = { hideCount += 1 }
        
        // When
        sut.send(.transcriptionFailed(sessionID: sessionID, error: "Network error"))
        
        // Then
        XCTAssertEqual(sut.state, .error(message: "Network error"))
        XCTAssertEqual(hideCount, 1)
    }

    func testTranscriptionFailureDuringProcessing() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        sut.send(.transcriptionStarted(sessionID: sessionID))
        var hideCount = 0
        sut.onHidePanel = { hideCount += 1 }
        
        // When
        sut.send(.transcriptionFailed(sessionID: sessionID, error: "Network error"))
        
        // Then
        XCTAssertEqual(sut.state, .error(message: "Network error"))
        XCTAssertEqual(hideCount, 1)
    }
    
    func testEmptyTranscription() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        
        // When
        sut.send(.transcriptionCompleted(sessionID: sessionID, text: "   "))
        
        // Then
        XCTAssertEqual(sut.state, .empty)
    }
    
    func testInsertionFailure() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        
        // When
        sut.onInsertText = { _ in .failed("Failed to insert text. Please try again.") }
        sut.send(.transcriptionCompleted(sessionID: sessionID, text: "Important text"))
        
        // Then
        XCTAssertEqual(sut.state, .error(message: "Failed to insert text. Please try again."))
    }

    func testCopiedOnlyDelivery() throws {
        // Given
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()

        // When
        sut.onInsertText = { _ in .copiedOnly }
        sut.send(.transcriptionCompleted(sessionID: sessionID, text: "Important text"))

        // Then
        XCTAssertEqual(sut.state, .copiedToClipboard)
    }

    func testStopCapturesFinalContextAndRunsOnlyOnce() throws {
        sut.send(.hotkeyPressed(context: .prose))
        let sessionID = try requireActiveSessionID()
        var stoppedSessionIDs: [UUID] = []
        sut.onStopRecording = { stoppedSessionIDs.append($0) }

        sut.send(.hotkeyPressed(context: .code))
        sut.send(.hotkeyPressed(context: .prose))

        XCTAssertEqual(stoppedSessionIDs, [sessionID])
        XCTAssertEqual(sut.currentContext, .code)
        XCTAssertTrue(sut.isStopRequested)
    }

    func testStaleTranscriptionEventsCannotAffectNewSession() throws {
        sut.send(.hotkeyPressed(context: .prose))
        let oldSessionID = try requireActiveSessionID()
        sut.send(.escapePressed)
        sut.send(.dismissCompleted)

        sut.send(.hotkeyPressed(context: .code))
        let newSessionID = try requireActiveSessionID()
        var insertedText: String?
        sut.onInsertText = {
            insertedText = $0
            return .inserted
        }

        sut.send(.transcriptionStarted(sessionID: oldSessionID))
        sut.send(.transcriptionCompleted(sessionID: oldSessionID, text: "stale"))

        XCTAssertEqual(sut.state, .recording)
        XCTAssertEqual(sut.activeSessionID, newSessionID)
        XCTAssertNil(insertedText)
    }

    private func requireActiveSessionID() throws -> UUID {
        try XCTUnwrap(sut.activeSessionID, "Expected an active dictation session")
    }
}
