import AppKit
import PermissionFlow
import XCTest
@testable import OpenDictation

@MainActor
final class PermissionPageTests: XCTestCase {
    private let suite = "PermissionPageTests"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testMissingPermissionsOpenThePageOncePerBuild() {
        let flow = flow(answering: .missing)
        defer { flow.close() }

        flow.showOncePerBuild("1", defaults: defaults)
        XCTAssertTrue(isPageVisible)
        flow.close()
        XCTAssertFalse(isPageVisible)

        flow.showOncePerBuild("1", defaults: defaults)
        XCTAssertFalse(isPageVisible)

        flow.showOncePerBuild("2", defaults: defaults)
        XCTAssertTrue(isPageVisible)
    }

    func testControlOfChosenAppsOnlyOpensThePage() {
        let flow = flow(answering: .chosenAppsOnly)
        defer { flow.close() }

        flow.showOncePerBuild("1", defaults: defaults)
        XCTAssertTrue(isPageVisible)
    }

    func testAllowedPermissionsOpenNoPage() {
        flow(answering: .allowed).showOncePerBuild("1", defaults: defaults)
        XCTAssertFalse(isPageVisible)
    }

    private var isPageVisible: Bool {
        NSApp.windows.contains { $0.isVisible && $0.title == FlowContent.app.appName }
    }

    private func flow(answering state: PermissionState) -> PermissionFlow {
        PermissionFlow(content: .app, system: PermissionSystem(state: { _ in state }, request: { _ in .answered }))
    }
}
