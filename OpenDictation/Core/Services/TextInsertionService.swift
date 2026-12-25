import AppKit
import ApplicationServices
import Carbon.HIToolbox
import os.log

/// Result of attempting to deliver transcribed text to the user.
enum TextDeliveryResult: Equatable {
    case inserted
    case copiedOnly
    case failed(String)
}

/// Service for inserting text into the focused application via Universal Paste.
///
/// Implements the "Always Paste" strategy with Apple-quality hardening:
/// 1. Save current clipboard state (all types, not just string)
/// 2. Set text to clipboard, then check changeCount and read the text back
/// 3. Simulate Cmd+V via CGEvent with explicit key events
/// 4. Restore previous clipboard state after a bounded delay
///
/// Hardening techniques from industry analysis:
/// - `.combinedSessionState` for proper event coordination
/// - Full pasteboard preservation (all types)
/// - Event source suppression to prevent input interference
/// - Explicit Command key events for maximum app compatibility
@MainActor
final class TextInsertionService {
    
    private let logger = Logger.app(category: "TextInsertionService")
    private let accessibilityChecker: AccessibilityChecker
    private let pasteSimulator: (() -> Bool)?
    private let clipboardRestoreDelay: Duration
    
    // MARK: - Deferred Clipboard Restoration
    
    /// What to put back after a successful paste. `changeCount` is the pasteboard generation
    /// written by this service. Any later write belongs to the user or another app, even when
    /// it contains the same text.
    private var pendingRestore: (snapshot: PasteboardSnapshot, changeCount: Int)?

    /// Restores the clipboard once the target app has had time to read the paste.
    private var clipboardRestoreTask: Task<Void, Never>?
    
    // MARK: - Lifecycle
    
    init(
        accessibilityChecker: AccessibilityChecker = SystemAccessibilityChecker(),
        pasteSimulator: (() -> Bool)? = nil,
        clipboardRestoreDelay: Duration = .seconds(2)
    ) {
        self.accessibilityChecker = accessibilityChecker
        self.pasteSimulator = pasteSimulator
        self.clipboardRestoreDelay = clipboardRestoreDelay
    }
    
    // MARK: - Public API
    
    /// Inserts text using the universal paste method.
    ///
    /// - Parameter text: The text to insert.
    /// - Returns: A delivery result describing whether text was pasted, copied, or failed.
    func insertText(_ text: String) -> TextDeliveryResult {
        // A new delivery must not replace restoration state from an earlier paste.
        restoreClipboard()

        let pasteboard = NSPasteboard.general
        
        let canPaste = accessibilityChecker.isAccessibilityGranted
        let snapshot = PasteboardSnapshot(of: pasteboard)
        let insertedChangeCount: Int

        switch writeAndVerifyText(text, to: pasteboard) {
        case .verified(let changeCount):
            insertedChangeCount = changeCount
        case .ownershipChanged:
            return .failed("Clipboard changed before paste. Try again.")
        case .failed(let changeCount):
            restore(snapshot, to: pasteboard, ifUnchangedSince: changeCount)
            return .failed(canPaste ? "Failed to verify clipboard content." : "Failed to copy text to clipboard.")
        }

        guard canPaste else {
            logger.warning("Accessibility permission missing - falling back to clipboard copy")
            return .copiedOnly
        }

        guard simulatePaste() else {
            logger.error("Failed to simulate paste")
            restore(snapshot, to: pasteboard, ifUnchangedSince: insertedChangeCount)
            return .failed("Failed to simulate paste.")
        }

        // Keep the generation returned by our write. Reading it again here could
        // mistake another app's copy for our own and restore over that newer data.
        pendingRestore = (snapshot, insertedChangeCount)
        scheduleClipboardRestore()
        return .inserted
    }
    
    /// Restores the clipboard to its previous state after a successful paste.
    ///
    /// Runs `clipboardRestoreDelay` after a paste, before the next insertion, on quit, and
    /// when a change to the notch screen cancels a dictation.
    func restoreClipboard() {
        clipboardRestoreTask?.cancel()
        clipboardRestoreTask = nil

        guard let pending = pendingRestore else { return }
        pendingRestore = nil

        restore(pending.snapshot, to: .general, ifUnchangedSince: pending.changeCount)
    }
    
    // MARK: - Private Helpers

    private func scheduleClipboardRestore() {
        let delay = clipboardRestoreDelay

        clipboardRestoreTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            // A newer paste may have cancelled this task just after its sleep ended.
            guard !Task.isCancelled else { return }
            self?.restoreClipboard()
        }
    }
    
    /// changeCount identifies writes, so copying identical text still protects the
    /// user's newer clipboard contents from restoration.
    private func restore(
        _ snapshot: PasteboardSnapshot,
        to pasteboard: NSPasteboard,
        ifUnchangedSince changeCount: Int
    ) {
        guard pasteboard.changeCount == changeCount else {
            logger.debug("Clipboard changed since our write, skipping restore")
            return
        }
        guard snapshot.restore(to: pasteboard) else {
            logger.error("Failed to restore clipboard contents")
            return
        }
        logger.debug("Clipboard restored")
    }

    /// Simulates pressing Cmd+V to paste with explicit key events.
    ///
    /// Uses `.combinedSessionState` for proper event coordination and
    /// posts 4 explicit events (Cmd down, V down, V up, Cmd up) for
    /// maximum app compatibility.
    private func simulatePaste() -> Bool {
        if let pasteSimulator {
            return pasteSimulator()
        }

        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            logger.error("Failed to create event source")
            return false
        }
        
        // Configure event source to suppress user keyboard input during paste
        // This prevents user typing from interfering with the paste operation
        // Mouse and system events (volume, brightness) are still permitted
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        
        let cmdKeyCode = CGKeyCode(kVK_Command)
        let vKeyCode = Self.pasteKeyCode(in: TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())
        
        // Create all 4 events for explicit Command+V sequence
        guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: cmdKeyCode, keyDown: true),
              let vDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let vUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false),
              let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: cmdKeyCode, keyDown: false) else {
            logger.error("Failed to create paste events")
            return false
        }
        
        // Set Command flag on V events for apps that check flags
        vDown.flags = .maskCommand
        vUp.flags = .maskCommand
        
        // Post events in sequence: Cmd↓ → V↓ → V↑ → Cmd↑
        cmdDown.post(tap: .cghidEventTap)
        vDown.post(tap: .cghidEventTap)
        vUp.post(tap: .cghidEventTap)
        cmdUp.post(tap: .cghidEventTap)
        return true
    }
    
    /// The key that types "v" on `layout` while Command is held.
    ///
    /// Virtual key codes name physical keys, so `kVK_ANSI_V` is only Cmd+V on QWERTY layouts.
    /// Command is part of the lookup because layouts such as "Dvorak - QWERTY ⌘" change under it.
    static func pasteKeyCode(in layout: TISInputSource) -> CGKeyCode {
        let qwertyKeyCode = CGKeyCode(kVK_ANSI_V)
        guard let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else {
            return qwertyKeyCode
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let commandModifier = UInt32(cmdKey >> 8) & 0xFF

        return layoutData.withUnsafeBytes { buffer in
            guard let keyboardLayout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return qwertyKeyCode
            }
            // Prefer the QWERTY position, so a layout with two "v" keys keeps today's behaviour.
            for keyCode in [qwertyKeyCode] + (0..<CGKeyCode(128)).map({ $0 }) {
                var deadKeyState: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keyboardLayout, keyCode, UInt16(kUCKeyActionDown), commandModifier,
                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                    &deadKeyState, characters.count, &length, &characters
                )
                if status == noErr, String(utf16CodeUnits: characters, count: length) == "v" {
                    return keyCode
                }
            }
            return qwertyKeyCode
        }
    }

    // MARK: - Clipboard Verification

    private enum ClipboardWriteResult {
        case verified(changeCount: Int)
        case failed(changeCount: Int)
        case ownershipChanged
    }

    private func writeAndVerifyText(_ text: String, to pasteboard: NSPasteboard) -> ClipboardWriteResult {
        // clearContents returns the generation at the moment we take ownership.
        // Never substitute a later read, which may belong to another app.
        let changeCount = pasteboard.clearContents()
        let isWritten = pasteboard.setString(text, forType: .string)
            && pasteboard.string(forType: .string) == text
        guard pasteboard.changeCount == changeCount else { return .ownershipChanged }
        guard isWritten else {
            logger.error("Clipboard text could not be written or read back")
            return .failed(changeCount: changeCount)
        }
        return .verified(changeCount: changeCount)
    }
}
