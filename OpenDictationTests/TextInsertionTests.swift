import XCTest
import AppKit
import Carbon.HIToolbox
@testable import OpenDictation

@MainActor
final class TextInsertionTests: XCTestCase {
    
    private var sut: TextInsertionService!
    private let pasteboard = NSPasteboard.general
    private var pasteboardSnapshot: [[NSPasteboard.PasteboardType: Data]] = []
    
    override func setUp() async throws {
        try await super.setUp()
        pasteboardSnapshot = savePasteboardContents(pasteboard)
        sut = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: { true }
        )
        pasteboard.clearContents()
    }
    
    override func tearDown() async throws {
        restorePasteboardContents(pasteboardSnapshot, to: pasteboard)
        pasteboardSnapshot = []
        sut = nil
        try await super.tearDown()
    }
    
    // MARK: - Clipboard Preservation
    
    func testPreservesComplexClipboardContent() {
        // Given
        let originalText = "Plain Text"
        let rtfData = "{\\rtf1\\ansicontent}".data(using: .utf8)!
        
        pasteboard.declareTypes([.string, .rtf], owner: nil)
        pasteboard.setString(originalText, forType: .string)
        pasteboard.setData(rtfData, forType: .rtf)
        
        let newText = "Dictated Text"
        
        // When
        XCTAssertEqual(sut.insertText(newText), .inserted)
        sut.restoreClipboard()
        
        // Then
        XCTAssertEqual(pasteboard.string(forType: .string), originalText)
        XCTAssertEqual(pasteboard.data(forType: .rtf), rtfData)
    }

    func testAutomaticallyRestoresClipboardWithoutUIDismissal() async throws {
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("Original Content", forType: .string)
        let automaticRestoreSut = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: { true },
            clipboardRestoreDelay: .milliseconds(10)
        )

        XCTAssertEqual(automaticRestoreSut.insertText("Dictated Text"), .inserted)
        XCTAssertEqual(pasteboard.string(forType: .string), "Dictated Text")

        let didRestore = try await waitForPasteboardString(
            "Original Content",
            timeout: 1
        )

        XCTAssertTrue(didRestore, "Clipboard restoration did not finish before the timeout")
    }
    
    // MARK: - Fallback Logic
    
    func testFallbackToClipboardOnlyWhenNoAccessibility() {
        // Given
        let fallbackSut = TextInsertionService(isAccessibilityGranted: { false })
        let newText = "Fallback Text"
        
        // When
        let result = fallbackSut.insertText(newText)
        
        // Then
        XCTAssertEqual(result, .copiedOnly, "Should return copiedOnly when accessibility is missing")
        XCTAssertEqual(pasteboard.string(forType: .string), newText, "Should still set clipboard as fallback")
    }

    func testReportsFailureWhenPasteSimulationFails() {
        // Given
        let failingSut = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: { false }
        )
        pasteboard.clearContents()
        pasteboard.setString("Original", forType: .string)

        // When
        let result = failingSut.insertText("New Text")

        // Then
        XCTAssertEqual(result, .failed("Failed to simulate paste."))
        XCTAssertEqual(pasteboard.string(forType: .string), "Original")
    }
    
    // MARK: - Verification Logic
    
    func testDoesNotRestoreAfterUserCopiesIdenticalText() {
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("Original Content", forType: .string)

        XCTAssertEqual(sut.insertText("Dictated Text"), .inserted)

        pasteboard.clearContents()
        pasteboard.setString("Dictated Text", forType: .string)
        sut.restoreClipboard()

        XCTAssertEqual(pasteboard.string(forType: .string), "Dictated Text")
    }

    func testPreservesClipboardWrittenDuringPasteSimulation() {
        let pasteboard = pasteboard
        pasteboard.clearContents()
        pasteboard.setString("Original Content", forType: .string)
        let service = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: {
                pasteboard.clearContents()
                pasteboard.setString("Dictated Text", forType: .string)
                return true
            }
        )

        XCTAssertEqual(service.insertText("Dictated Text"), .inserted)
        service.restoreClipboard()

        XCTAssertEqual(pasteboard.string(forType: .string), "Dictated Text")
    }

    func testFailedPasteDoesNotOverwriteANewerClipboardWrite() {
        let pasteboard = pasteboard
        pasteboard.clearContents()
        pasteboard.setString("Original Content", forType: .string)
        let service = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: {
                pasteboard.clearContents()
                pasteboard.setString("User Copied", forType: .string)
                return false
            }
        )

        XCTAssertEqual(service.insertText("Dictated Text"), .failed("Failed to simulate paste."))
        service.restoreClipboard()

        XCTAssertEqual(pasteboard.string(forType: .string), "User Copied")
    }

    func testOverdueRestoreDoesNotUndoANewerPaste() async throws {
        pasteboard.clearContents()
        pasteboard.setString("Original Content", forType: .string)
        let service = TextInsertionService(
            isAccessibilityGranted: { true },
            pasteSimulator: { true },
            clipboardRestoreDelay: .milliseconds(300)
        )

        XCTAssertEqual(service.insertText("First"), .inserted)
        try await Task.sleep(for: .milliseconds(20))
        // The first delay ends while the main thread is busy, so its restore is still waiting to run.
        usleep(400_000)
        XCTAssertEqual(service.insertText("Second"), .inserted)
        try await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(pasteboard.string(forType: .string), "Second")
    }

    private func waitForPasteboardString(
        _ expected: String,
        timeout: TimeInterval
    ) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            if pasteboard.string(forType: .string) == expected {
                return true
            }
            try await Task.sleep(for: .milliseconds(5))
        }

        return pasteboard.string(forType: .string) == expected
    }

    private func savePasteboardContents(
        _ pasteboard: NSPasteboard
    ) -> [[NSPasteboard.PasteboardType: Data]] {
        var items: [[NSPasteboard.PasteboardType: Data]] = []

        for item in pasteboard.pasteboardItems ?? [] {
            var itemData: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    itemData[type] = data
                }
            }
            if !itemData.isEmpty {
                items.append(itemData)
            }
        }

        return items
    }

    private func restorePasteboardContents(
        _ savedItems: [[NSPasteboard.PasteboardType: Data]],
        to pasteboard: NSPasteboard
    ) {
        pasteboard.clearContents()

        guard !savedItems.isEmpty else { return }

        let pasteboardItems = savedItems.map { itemData in
            let item = NSPasteboardItem()
            for (type, data) in itemData {
                item.setData(data, forType: type)
            }
            return item
        }

        XCTAssertTrue(
            pasteboard.writeObjects(pasteboardItems),
            "Failed to restore pasteboard contents"
        )
    }

    func testPasteKeyCodeFollowsKeyboardLayout() throws {
        let cases: [(String, Int)] = [
            ("com.apple.keylayout.US", kVK_ANSI_V),
            ("com.apple.keylayout.Dvorak", kVK_ANSI_Period),
            ("com.apple.keylayout.DVORAK-QWERTYCMD", kVK_ANSI_V)
        ]
        for (layoutID, expected) in cases {
            let filter = [kTISPropertyInputSourceID as String: layoutID] as CFDictionary
            let layouts = TISCreateInputSourceList(filter, true).takeRetainedValue() as? [TISInputSource]
            let layout = try XCTUnwrap(layouts?.first, layoutID)
            XCTAssertEqual(TextInsertionService.pasteKeyCode(in: layout), CGKeyCode(expected), layoutID)
        }
    }
}
