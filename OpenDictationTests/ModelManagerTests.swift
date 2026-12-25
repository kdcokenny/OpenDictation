@testable import OpenDictation
import Network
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
        
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelManagerTests_\(UUID().uuidString)", isDirectory: true)
        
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
    
    func testIsDownloaded() async throws {
        try await sut.waitForInitialScan()
        XCTAssertFalse(sut.isModelDownloaded(bundledModel.name))
        
        try validModelContents.write(to: tempDirectory.appendingPathComponent(bundledModel.filename))
        let manager = ModelManager(modelsDirectory: tempDirectory, models: [bundledModel])
        try await manager.waitForInitialScan()
        
        XCTAssertEqual(manager.downloadedModels.map(\.name), [bundledModel.name])
        XCTAssertTrue(manager.isModelDownloaded(bundledModel.name))
    }
    
    func testValidateSelectedModelFallsBackToBundled() async throws {
        // Given: We have a bundled model file on disk
        let bundled = bundledModel
        let bundledPath = tempDirectory.appendingPathComponent(bundled.filename)
        try validModelContents.write(to: bundledPath)
        let manager = ModelManager(modelsDirectory: tempDirectory, models: [bundled])
        try await manager.waitForInitialScan()
        
        manager.selectedModelName = "non-existent-model"
        
        // When
        manager.validateSelectedModelExists()
        
        // Then
        XCTAssertEqual(manager.selectedModelName, bundled.name, "Should fall back to bundled model if selected is missing")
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

        UserDefaults.standard.set("es", forKey: "language")
        await manager.checkAndUpgradeIfNeeded()

        XCTAssertEqual(manager.selectedModelName, "ggml-base")
    }

    func testResetToAutomaticUsesTheBundledModelWhileTheRecommendedOneIsMissing() async {
        let manager = managerWithInstalledModels(["ggml-tiny", "ggml-base.en"], selected: "ggml-tiny")
        manager.selectModel("ggml-base.en")
        UserDefaults.standard.set("es", forKey: "language")

        await manager.resetToAutomatic()

        XCTAssertFalse(manager.isModelDownloaded(manager.recommendedModelName))
        XCTAssertEqual(manager.selectedModelName, "ggml-tiny")
    }

    func testSwitchingToEnglishSelectsAnInstalledEnglishModel() async {
        let manager = managerWithInstalledModels(["ggml-base.en", "ggml-base"], selected: "ggml-base")
        UserDefaults.standard.set("en", forKey: "language")

        await manager.checkAndUpgradeIfNeeded()

        XCTAssertEqual(manager.selectedModelName, "ggml-base.en")
        XCTAssertFalse(manager.isManualModelOverride)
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
            downloadURL: "file:///missing/model.bin", expectedByteCount: 1, sha256: "",
            isMultilingual: true
        )
    }

    /// An 8 GB M2 Mac, where the language decides between the two base models.
    /// Macs have no cellular interface, so the monitor keeps automatic downloads off.
    private func managerWithInstalledModels(_ names: [String], selected: String) -> ModelManager {
        let installed = names.map {
            DownloadedModel(name: $0, url: tempDirectory.appendingPathComponent("\($0).bin"))
        }
        UserDefaults.standard.set(selected, forKey: "selectedLocalModel")
        return ModelManager(
            modelsDirectory: tempDirectory,
            capabilities: SystemCapabilities(ramGB: 8, chipGeneration: 2),
            networkMonitor: NWPathMonitor(requiredInterfaceType: .cellular),
            modelScanner: { _, _ in
                ModelDirectoryScan(
                    downloadedModels: installed, validationErrors: [:], unrecognizedFiles: [], directoryError: nil
                )
            }
        )
    }

    func testEmptyStoredLanguageBecomesAutoDetection() {
        UserDefaults.standard.set("", forKey: "language")

        let manager = managerWithInstalledModels(["ggml-base"], selected: "ggml-base")

        XCTAssertNil(UserDefaults.standard.string(forKey: "language"))
        XCTAssertEqual(manager.recommendedModelName, "ggml-base")
    }

    func testUnknownSelectedModelFailsLanguageValidation() {
        sut.selectedModelName = "unknown-model"

        XCTAssertFalse(sut.currentModelSupportsLanguage("en"))
    }

    func testInitializationRemovesOrphanedPartialFiles() throws {
        let orphan = tempDirectory.appendingPathComponent(".model.crashed.partial")
        try Data("incomplete".utf8).write(to: orphan)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -(25 * 60 * 60))],
            ofItemAtPath: orphan.path
        )

        _ = ModelManager(modelsDirectory: tempDirectory, models: [bundledModel])

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testInitializationPreservesRecentPartialFiles() throws {
        let recentPartial = tempDirectory.appendingPathComponent(".model.active.partial")
        try Data("in progress".utf8).write(to: recentPartial)

        _ = ModelManager(modelsDirectory: tempDirectory, models: [bundledModel])

        XCTAssertTrue(FileManager.default.fileExists(atPath: recentPartial.path))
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

    func testResponseValidatorRejectsHTTPError() throws {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com/model.bin")!,
            statusCode: 404,
            httpVersion: nil,
            headerFields: nil
        )!

        XCTAssertThrowsError(try ModelDownloadResponseValidator.validate(response)) { error in
            guard case ModelDownloadError.invalidHTTPStatus(404) = error else {
                return XCTFail("Expected invalidHTTPStatus, got \(error)")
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
