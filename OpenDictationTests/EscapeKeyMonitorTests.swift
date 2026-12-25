import AppKit
import XCTest
@testable import OpenDictation

@MainActor
final class EscapeKeyMonitorTests: XCTestCase {

    /// Toggle and hold mode share one shortcut, so the same matrix covers both.
    func testModifierMatrix() {
        let shortcuts: [(name: String, modifiers: NSEvent.ModifierFlags, accepted: [NSEvent.ModifierFlags])] = [
            ("no shortcut or no modifiers", [], [[]]),
            ("Option", [.option], [[], [.option]]),
            (
                "Command+Shift",
                [.command, .shift],
                [[], [.command], [.shift], [.command, .shift]]
            )
        ]

        for shortcut in shortcuts {
            for held in Self.allModifierCombinations {
                // Caps Lock and Fn must not change the result.
                for ignored: NSEvent.ModifierFlags in [[], [.capsLock], [.function], [.capsLock, .function]] {
                    XCTAssertEqual(
                        EscapeKeyMonitor.isCancel(
                            modifiers: held.union(ignored),
                            shortcutModifiers: shortcut.modifiers
                        ),
                        shortcut.accepted.contains(held),
                        "\(shortcut.name): held \(held.rawValue), ignored \(ignored.rawValue)"
                    )
                }
            }
        }
    }

    func testOnlyRecordingAndProcessingAreCancellable() {
        let states: [(DictationState, Bool)] = [
            (.idle, false),
            (.recording, true),
            (.processing, true),
            (.success, false),
            (.copiedToClipboard, false),
            (.error(message: "Failed"), false),
            (.empty, false),
            (.cancelled, false)
        ]
        for (state, isCancellable) in states {
            XCTAssertEqual(state.isCancellable, isCancellable, "\(state)")
        }
    }

    private static let allModifierCombinations: [NSEvent.ModifierFlags] = {
        let modifiers: [NSEvent.ModifierFlags] = [.shift, .control, .option, .command]
        return (0..<16).map { bits in
            var combination: NSEvent.ModifierFlags = []
            for (index, modifier) in modifiers.enumerated() where bits & (1 << index) != 0 {
                combination.insert(modifier)
            }
            return combination
        }
    }()
}
