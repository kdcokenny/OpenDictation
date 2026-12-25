import CoreML
import FluidAudio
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
            directory.appendingPathComponent(version.rawValue)
        })
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        sut = nil
    }

    func testMissingCacheIsNotReady() {
        XCTAssertFalse(sut.isDownloaded(.v2))
        XCTAssertFalse(sut.isPreparing(.v2))
    }

    func testLoadingInstalledModelsDuringPreparationKeepsPreparing() async {
        let (manager, preparation) = await startPreparation { _ in }

        do {
            _ = try await manager.modelsIfInstalled(.v3)
            XCTFail("Expected missing model error")
        } catch {
            XCTAssertTrue(manager.isPreparing(.v3))
        }

        manager.cancelPreparation(.v3)
        _ = await preparation.result
        XCTAssertFalse(manager.isPreparing(.v3))
        XCTAssertFalse(manager.isDownloaded(.v3))
        XCTAssertNil(manager.downloadProgress[.v3])
        XCTAssertNil(manager.lastError[.v3])
    }

    func testFinishedPreparationClearsProgressAndKeepsTheModels() async throws {
        let directory = tempDirectory!
        let models = try await placeholderModels()
        let manager = ParakeetModelManager(
            cacheDirectory: { _ in directory.appendingPathComponent("missing") },
            downloadAndLoad: { _, _, reportProgress in
                reportProgress(0.25)
                return models
            }
        )

        try await manager.prepare(.v3)

        XCTAssertFalse(manager.isPreparing(.v3))
        XCTAssertNil(manager.downloadProgress[.v3])
        XCTAssertNil(manager.lastError[.v3])
        _ = try await manager.modelsIfInstalled(.v3)
    }

    func testFailedPreparationReportsTheErrorAndAllowsARetry() async throws {
        let directory = tempDirectory!
        let manager = ParakeetModelManager(
            cacheDirectory: { _ in directory.appendingPathComponent("missing") },
            downloadAndLoad: { _, _, _ in throw URLError(.notConnectedToInternet) }
        )

        for _ in 1...2 {
            do {
                try await manager.prepare(.v3)
                XCTFail("Expected the download error")
            } catch {
                XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
            }
            XCTAssertFalse(manager.isPreparing(.v3))
            XCTAssertNil(manager.downloadProgress[.v3])
            XCTAssertNotNil(manager.lastError[.v3])
        }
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

    /// Wraps the smallest valid Core ML model: an identity function with one number in and out.
    private func placeholderModels() async throws -> AsrModels {
        let feature: [UInt8] = [0x0A, 0x01, 0x78, 0x1A, 0x02, 0x12, 0x00]
        let specification = Data([0x08, 0x01, 0x12, 0x12, 0x0A, 0x07] + feature + [0x52, 0x07] + feature + [0xA2, 0x38, 0x00])
        let source = tempDirectory.appendingPathComponent("identity.mlmodel")
        try specification.write(to: source)
        let compiled = try await MLModel.compileModel(at: source)
        defer { try? FileManager.default.removeItem(at: compiled) }
        let model = try MLModel(contentsOf: compiled)
        return AsrModels(
            encoder: nil, preprocessor: model, decoder: model, joint: model,
            configuration: MLModelConfiguration(), vocabulary: [:], version: .v3
        )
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

    func testInstalledOnlyLoadRejectsMissingCacheWithoutDownloading() async {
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

        XCTAssertFalse(sut.isDownloaded(.v3))
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: tempDirectory.path),
            []
        )
    }
}
