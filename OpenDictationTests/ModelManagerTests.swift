@testable import OpenDictation
import XCTest

@MainActor
final class ModelManagerTests: XCTestCase {
    
    var tempDirectory: URL!
    var sut: ModelManager!
    private let defaultsKeys = ["selectedLocalModel", "isManualModelOverride", "language"]
    private var previousDefaults: [String: Any] = [:]

    private let validModelContents = Data("valid model".utf8)

    private var bundledModel: WhisperModel {
        WhisperModel(
            name: "test-whisper",
            size: "11 bytes",
            downloadURL: "https://example.com/test-whisper.bin",
            expectedByteCount: 11,
            sha256: "fe8d07f0cc8f22537e1bad3404430bec54ad778abbe9a7f15eec0e2b932e5a58",
            isMultilingual: true,
            isBundled: true
        )
    }
    
    override func setUp() async throws {
        try await super.setUp()
        
        // Create a unique temporary directory for each test
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelManagerTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        
        for key in defaultsKeys {
            previousDefaults[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(bundledModel.name, forKey: "selectedLocalModel")
        sut = ModelManager(modelsDirectory: tempDirectory, models: [bundledModel])
    }
    
    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDirectory)
        for key in defaultsKeys {
            if let value = previousDefaults[key] {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        try await super.tearDown()
    }
    
    func testInitializationCreatesDirectory() {
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.path))
    }

    func testInitialScanDoesNotPublishInvalidModel() async throws {
        let invalidModel = tempDirectory.appendingPathComponent(bundledModel.filename)
        try Data("short".utf8).write(to: invalidModel)

        let manager = ModelManager(modelsDirectory: tempDirectory, models: [bundledModel])
        try await manager.waitForInitialScan()

        XCTAssertTrue(manager.downloadedModels.isEmpty)
        XCTAssertNotNil(manager.downloadErrors[bundledModel.name])
    }

    func testCancellingInitialScanWaitLeavesSharedScanRunning() async throws {
        let scanGate = BlockingOperationGate()
        let manager = ModelManager(
            modelsDirectory: tempDirectory,
            models: [bundledModel],
            modelScanner: { _, _ in
                scanGate.pause()
                return ModelDirectoryScan(
                    downloadedModels: [],
                    validationErrors: [:],
                    unrecognizedFiles: [],
                    directoryError: nil
                )
            }
        )
        await fulfillment(of: [scanGate.started], timeout: 5)

        let waiterStarted = expectation(description: "Initial scan waiter started")
        let waiting = Task { @MainActor in
            waiterStarted.fulfill()
            try await manager.waitForInitialScan()
        }
        await fulfillment(of: [waiterStarted], timeout: 1)
        waiting.cancel()

        var observedCancellation = false
        do {
            try await waiting.value
        } catch is CancellationError {
            observedCancellation = true
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        let scanContinuedAfterWaitCancellation = !scanGate.hasFinished
        scanGate.resume()
        try await manager.waitForInitialScan()

        XCTAssertTrue(observedCancellation)
        XCTAssertTrue(scanContinuedAfterWaitCancellation)
        XCTAssertTrue(scanGate.hasFinished)
    }
    
    func testLoadDownloadedModels() async throws {
        // Given: Create a dummy model file
        let modelFile = tempDirectory.appendingPathComponent(bundledModel.filename)
        try validModelContents.write(to: modelFile)
        
        // When
        try await sut.loadDownloadedModels()
        
        // Then
        XCTAssertEqual(sut.downloadedModels.count, 1)
        XCTAssertEqual(sut.downloadedModels.first?.name, bundledModel.name)
    }
    
    func testIsDownloaded() async throws {
        let model = bundledModel
        XCTAssertFalse(sut.isDownloaded(model))
        
        let path = tempDirectory.appendingPathComponent(model.filename)
        try validModelContents.write(to: path)
        
        try await sut.loadDownloadedModels()
        XCTAssertTrue(sut.isDownloaded(model))
    }
    
    func testValidateSelectedModelFallsBackToBundled() async throws {
        // Given: We have a bundled model file on disk
        let bundled = bundledModel
        let bundledPath = tempDirectory.appendingPathComponent(bundled.filename)
        try validModelContents.write(to: bundledPath)
        try await sut.loadDownloadedModels()
        
        // Set selected model to something non-existent
        sut.selectedModelName = "non-existent-model"
        XCTAssertEqual(sut.selectedModelName, "non-existent-model")
        
        // When
        sut.validateSelectedModelExists()
        
        // Then
        XCTAssertEqual(sut.selectedModelName, bundled.name, "Should fall back to bundled model if selected is missing")
    }
    
    func testRecommendedModelName() {
        // This is a logic test for the recommendation engine
        let name = sut.recommendedModelName
        XCTAssertFalse(name.isEmpty)
        // By default on most Macs it should be ggml-base or ggml-tiny
        XCTAssertTrue(name.contains("ggml-"))
    }

    func testUnsetLanguageRecommendsAndSelectsTheMultilingualModel() async throws {
        let manager = managerWithInstalledModels(["ggml-tiny", "ggml-base"], selected: "ggml-tiny")
        XCTAssertEqual(manager.recommendedModelName, "ggml-base")

        await manager.checkAndUpgradeIfNeeded()

        XCTAssertEqual(manager.selectedModelName, "ggml-base")
        XCTAssertFalse(manager.isManualModelOverride)
        // Choosing by the system language would download a second model here.
        XCTAssertEqual(manager.downloadedModels.map(\.name), ["ggml-tiny", "ggml-base"])
        XCTAssertTrue(manager.downloadErrors.isEmpty)
    }

    func testStoredLanguageChangesTheRecommendation() {
        let manager = managerWithInstalledModels(["ggml-tiny"], selected: "ggml-tiny")

        UserDefaults.standard.set("en", forKey: "language")

        XCTAssertEqual(manager.recommendedModelName, "ggml-base.en")
    }

    func testUnsupportedLanguageReplacesAnAutomaticEnglishOnlyModel() async {
        let manager = managerWithInstalledModels(["ggml-base.en", "ggml-base"], selected: "ggml-base.en")
        XCTAssertFalse(manager.currentModelSupportsLanguage("es"))

        await manager.handleLanguageChange(to: "es")

        XCTAssertEqual(manager.selectedModelName, "ggml-base")
    }

    func testFinishedRequestSelectsTheModel() async throws {
        let manager = managerWithInstalledModels(["ggml-tiny", "ggml-base"], selected: "ggml-tiny")

        await manager.downloadAndSelect(try XCTUnwrap(PredefinedModels.find(byName: "ggml-base")))

        XCTAssertEqual(manager.selectedModelName, "ggml-base")
        XCTAssertTrue(manager.isManualModelOverride)
        XCTAssertNil(manager.requestedModelName)
    }

    func testFailedRequestKeepsTheSelectionUntilALaterChoiceClearsIt() async {
        await sut.downloadAndSelect(undownloadableModel)

        XCTAssertEqual(sut.requestedModelName, undownloadableModel.name)
        XCTAssertNotNil(sut.downloadErrors[undownloadableModel.name])
        XCTAssertEqual(sut.selectedModelName, bundledModel.name)
        XCTAssertFalse(sut.isManualModelOverride)

        sut.selectModel(bundledModel.name)

        XCTAssertNil(sut.requestedModelName)
        XCTAssertTrue(sut.isManualModelOverride)
    }

    func testResetToAutomaticClearsTheRequest() async {
        let manager = managerWithInstalledModels(["ggml-tiny", "ggml-base"], selected: "ggml-tiny")
        await manager.downloadAndSelect(undownloadableModel)

        await manager.resetToAutomatic()

        XCTAssertNil(manager.requestedModelName)
        XCTAssertEqual(manager.selectedModelName, "ggml-base")
    }

    func testDownloadsHaveNoTotalTimeLimitAndUseMeteredNetworksOnlyWhenAllowed() {
        let automatic = ModelDownloader.sessionConfiguration(allowsMeteredNetwork: false)
        XCTAssertEqual(automatic.timeoutIntervalForRequest, 60)
        XCTAssertEqual(
            automatic.timeoutIntervalForResource,
            URLSessionConfiguration.default.timeoutIntervalForResource
        )
        XCTAssertFalse(automatic.allowsExpensiveNetworkAccess)
        XCTAssertFalse(automatic.allowsConstrainedNetworkAccess)

        let confirmed = ModelDownloader.sessionConfiguration(allowsMeteredNetwork: true)
        XCTAssertTrue(confirmed.allowsExpensiveNetworkAccess)
        XCTAssertTrue(confirmed.allowsConstrainedNetworkAccess)
    }

    func testWhisperSupportsMaltese() {
        XCTAssertEqual(WhisperLanguages.all["mt"], "Maltese")
        XCTAssertTrue(LocalSpeechEngine.whisper.supportsLanguage("mt"))
    }

    func testEnglishOnlyModelStillAcceptsAutoDetection() throws {
        let englishOnly = try XCTUnwrap(PredefinedModels.find(byName: "ggml-base.en"))

        XCTAssertFalse(englishOnly.isMultilingual)
        XCTAssertTrue(englishOnly.supportsLanguage("auto"))
        XCTAssertTrue(englishOnly.supportsLanguage("en"))
        XCTAssertFalse(englishOnly.supportsLanguage("es"))
    }

    func testRecommendedModelExistsForEveryTierAndLanguage() {
        func name(_ tier: PredefinedModels.ModelTier, _ language: String) -> String {
            PredefinedModels.recommendedModel(forLanguage: language, tier: tier).name
        }

        XCTAssertEqual(name(.tiny, "en"), "ggml-tiny.en")
        XCTAssertEqual(name(.tiny, "auto"), "ggml-tiny")
        XCTAssertEqual(name(.base, "en"), "ggml-base.en")
        XCTAssertEqual(name(.base, "auto"), "ggml-base")
        XCTAssertEqual(name(.large, "en"), "ggml-large-v3-turbo-q5_0")
        XCTAssertEqual(name(.large, "auto"), "ggml-large-v3-turbo-q5_0")
    }

    private var undownloadableModel: WhisperModel {
        WhisperModel(
            name: "undownloadable", size: "1 byte",
            downloadURL: "http://example.com/not-https.bin", expectedByteCount: 1, sha256: "",
            isMultilingual: true
        )
    }

    /// An 8 GB M2 Mac, where the language decides between the two base models.
    private func managerWithInstalledModels(_ names: [String], selected: String) -> ModelManager {
        let installed = names.map {
            DownloadedModel(name: $0, url: tempDirectory.appendingPathComponent("\($0).bin"))
        }
        UserDefaults.standard.set(selected, forKey: "selectedLocalModel")
        return ModelManager(
            modelsDirectory: tempDirectory,
            capabilities: SystemCapabilities(ramGB: 8, chipGeneration: 2),
            modelScanner: { _, _ in
                ModelDirectoryScan(
                    downloadedModels: installed, validationErrors: [:], unrecognizedFiles: [], directoryError: nil
                )
            }
        )
    }

    func testLegacyEmptyLanguageUsesAutoDetection() {
        XCTAssertTrue(bundledModel.supportsLanguage(""))
    }

    func testUnknownSelectedModelFailsLanguageValidation() {
        sut.selectedModelName = "unknown-model"

        XCTAssertFalse(sut.currentModelSupportsLanguage("en"))
    }

    func testLoadDownloadedModelsRejectsWrongSize() async throws {
        let path = tempDirectory.appendingPathComponent(bundledModel.filename)
        try Data("short".utf8).write(to: path)

        try await sut.loadDownloadedModels()

        XCTAssertTrue(sut.downloadedModels.isEmpty)
        XCTAssertNotNil(sut.downloadErrors[bundledModel.name])
    }

    func testInitializationRemovesOrphanedPartialFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelManagerOrphanTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let orphan = directory.appendingPathComponent(".model.crashed.partial")
        try Data("incomplete".utf8).write(to: orphan)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -(25 * 60 * 60))],
            ofItemAtPath: orphan.path
        )

        let manager = ModelManager(modelsDirectory: directory, models: [bundledModel])

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        withExtendedLifetime(manager) {}
    }

    func testInitializationPreservesRecentPartialFiles() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelManagerActivePartialTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let recentPartial = directory.appendingPathComponent(".model.active.partial")
        try Data("in progress".utf8).write(to: recentPartial)

        let manager = ModelManager(modelsDirectory: directory, models: [bundledModel])

        XCTAssertTrue(FileManager.default.fileExists(atPath: recentPartial.path))
        withExtendedLifetime(manager) {}
    }

    func testValidatorRejectsWrongChecksum() throws {
        let path = tempDirectory.appendingPathComponent(bundledModel.filename)
        try Data("bad content".utf8).write(to: path)

        XCTAssertThrowsError(try ModelFileValidator.validate(fileAt: path, for: bundledModel)) { error in
            guard case ModelValidationError.checksumMismatch = error else {
                return XCTFail("Expected checksumMismatch, got \(error)")
            }
        }
    }

    func testAsyncValidatorCancelsDuringHashing() async throws {
        let path = tempDirectory.appendingPathComponent(bundledModel.filename)
        try validModelContents.write(to: path)
        let hashGate = BlockingOperationGate()
        let model = bundledModel

        let validation = Task.detached {
            try await ModelFileValidator.validateAsync(
                fileAt: path,
                for: model,
                onHashChunk: { hashGate.pause() }
            )
        }
        await fulfillment(of: [hashGate.started], timeout: 5)
        validation.cancel()
        let cancellationHappenedDuringHashing = !hashGate.hasFinished
        hashGate.resume()

        var observedCancellation = false
        do {
            try await validation.value
            XCTFail("Expected validation to be cancelled")
        } catch is CancellationError {
            observedCancellation = true
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }

        XCTAssertTrue(observedCancellation)
        XCTAssertTrue(cancellationHappenedDuringHashing)
        XCTAssertTrue(hashGate.hasFinished)
    }

    func testResponseValidatorRejectsHTTPError() throws {
        let path = tempDirectory.appendingPathComponent("response-error.bin")
        try validModelContents.write(to: path)
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com/model.bin")!,
            statusCode: 404,
            httpVersion: nil,
            headerFields: ["Content-Length": "11"]
        )!

        XCTAssertThrowsError(
            try ModelDownloadResponseValidator.validate(response, fileAt: path)
        ) { error in
            guard case ModelDownloadError.invalidHTTPStatus(404) = error else {
                return XCTFail("Expected invalidHTTPStatus, got \(error)")
            }
        }
    }

    func testResponseValidatorRejectsIncompleteBody() throws {
        let path = tempDirectory.appendingPathComponent("response-size.bin")
        try validModelContents.write(to: path)
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com/model.bin")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Length": "12"]
        )!

        XCTAssertThrowsError(
            try ModelDownloadResponseValidator.validate(response, fileAt: path)
        ) { error in
            guard case ModelDownloadError.responseSizeMismatch(expected: 12, actual: 11) = error else {
                return XCTFail("Expected responseSizeMismatch, got \(error)")
            }
        }
    }
}

private final class BlockingOperationGate: @unchecked Sendable {
    let started = XCTestExpectation(description: "Background operation started")
    private let proceed = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var finished = false

    var hasFinished: Bool {
        lock.withLock { finished }
    }

    func pause() {
        started.fulfill()
        _ = proceed.wait(timeout: .now() + 5)
        lock.withLock { finished = true }
    }

    func resume() {
        proceed.signal()
    }
}
