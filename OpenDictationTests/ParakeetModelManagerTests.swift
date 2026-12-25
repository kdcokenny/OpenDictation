import XCTest
@testable import OpenDictation

@MainActor
final class ParakeetModelManagerTests: XCTestCase {
    private var tempDirectory: URL!
    private var sut: ParakeetModelManager!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ParakeetModelManagerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: tempDirectory,
            withIntermediateDirectories: true
        )
        let directory = tempDirectory!
        sut = ParakeetModelManager(cacheDirectory: { version in
            let folderName = switch version {
            case .v2: "parakeet-tdt-0.6b-v2-coreml"
            case .v3: "parakeet-tdt-0.6b-v3-coreml"
            }
            return directory.appendingPathComponent(folderName)
        })
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        sut = nil
    }

    func testIncompleteCacheIsNotReady() {
        XCTAssertFalse(sut.isDownloaded(.v2))
        XCTAssertEqual(sut.readiness[.v2], .notDownloaded)
    }

    func testPrewarmDuringPreparationKeepsDownloadingState() async {
        let (manager, preparation) = await startPreparation { _ in }

        do {
            try await manager.prewarmIfInstalled(.v3)
            XCTFail("Expected missing model error")
        } catch {
            XCTAssertEqual(manager.readiness[.v3], .downloading)
        }

        manager.cancelPreparation(.v3)
        _ = await preparation.result
        XCTAssertEqual(manager.readiness[.v3], .notDownloaded)
    }

    func testProgressNeverMovesBackward() async throws {
        let (manager, preparation) = await startPreparation { reportProgress in
            reportProgress(0.25)
        }
        try await waitForProgress(0.5, in: manager)
        manager.cancelPreparation(.v3)
        _ = await preparation.result

        let (restarted, secondPreparation) = await startPreparation { reportProgress in
            // The first model finishes, then the next one starts its own sequence.
            [0.5, 1.0, 0.5, 0.0].forEach(reportProgress)
        }
        try await waitForProgress(1, in: restarted)
        // Updates arrive in order on the main actor, so let the later, lower ones land.
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(restarted.downloadProgress[.v3], 1)
        restarted.cancelPreparation(.v3)
        _ = await secondPreparation.result
    }

    private func startPreparation(
        report: @escaping @Sendable (@Sendable (Double) -> Void) -> Void
    ) async -> (ParakeetModelManager, Task<Void, Error>) {
        let started = expectation(description: "Preparation started")
        let directory = tempDirectory!
        let manager = ParakeetModelManager(
            cacheDirectory: { _ in directory.appendingPathComponent("missing") },
            downloadAndLoad: { _, _, reportProgress in
                report(reportProgress)
                started.fulfill()
                try await Task.sleep(for: .seconds(60))
                throw CancellationError()
            }
        )
        let preparation = Task { try await manager.prepare(.v3) }
        await fulfillment(of: [started], timeout: 5)
        return (manager, preparation)
    }

    private func waitForProgress(_ progress: Double, in manager: ParakeetModelManager) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while manager.downloadProgress[.v3] != progress, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(manager.downloadProgress[.v3], progress)
    }

    func testInstalledOnlyLoadRejectsIncompleteCacheWithoutDownloading() async {
        do {
            _ = try await sut.modelsIfInstalled(.v3)
            XCTFail("Expected missing model error")
        } catch let error as ParakeetError {
            guard case .modelNotDownloaded(.v3) = error else {
                return XCTFail("Expected v3 modelNotDownloaded, got \(error)")
            }
        } catch {
            XCTFail("Expected ParakeetError, got \(error)")
        }

        XCTAssertEqual(sut.readiness[.v3], .notDownloaded)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: tempDirectory.path),
            []
        )
    }
}
