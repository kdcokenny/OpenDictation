import AppKit
import XCTest
@testable import OpenDictation

@MainActor
final class NotchOverlayPanelTests: XCTestCase {

    func testNewPanelNeedsNoRebuildBeforeFirstShow() throws {
        let panel = NotchOverlayPanel(screen: try XCTUnwrap(NSScreen.screens.first))

        XCTAssertTrue(panel.isHealthy)
    }

    func testPanelMatchesItsUnchangedScreen() throws {
        let panel = NotchOverlayPanel(screen: try XCTUnwrap(NSScreen.screens.first))

        // AppKit can hand out a new NSScreen after a notification, so look it up again.
        XCTAssertTrue(panel.matches(try XCTUnwrap(NSScreen.screens.first)))
    }
}
