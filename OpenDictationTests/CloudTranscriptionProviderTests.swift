import Foundation
import XCTest
@testable import OpenDictation

final class CloudTranscriptionProviderTests: XCTestCase {

    private var audioURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        audioURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudTranscriptionProviderTests-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        try Data([0, 1, 2, 3]).write(to: audioURL)
    }

    override func tearDown() {
        if let audioURL { try? FileManager.default.removeItem(at: audioURL) }
        audioURL = nil

        super.tearDown()
    }

    func testTransientTimeoutRetriesAndReturnsTranscript() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            if attempts.increment() == 1 {
                throw URLError(.timedOut)
            }

            return try Self.successResponse(text: " Recovered transcript ")
        }

        let text = try await sut.transcribe(audioURL: audioURL, context: .prose)

        XCTAssertEqual(text, "Recovered transcript")
        XCTAssertEqual(attempts.count, 2)
    }

    func testRepeatedTimeoutReturnsSimpleTimeoutMessage() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            throw URLError(.timedOut)
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected transcription to time out")
        } catch TranscriptionError.transcriptionTimedOut {
            XCTAssertEqual(
                TranscriptionError.transcriptionTimedOut.localizedDescription,
                "Transcription timed out."
            )
            XCTAssertEqual(attempts.count, 2)
        }
    }

    func testCancellationIsNotMappedToNetworkError() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            throw CancellationError()
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected transcription to be cancelled")
        } catch is CancellationError {
            XCTAssertEqual(attempts.count, 1)
        }
    }

    func testCancellingAfterATransientErrorEndsAsACancellation() async throws {
        let attempts = AttemptCounter()
        let (failedUploads, signalFailedUpload) = AsyncStream<Void>.makeStream()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            signalFailedUpload.yield()
            throw URLError(.networkConnectionLost)
        }

        let transcription = Task { [audioURL] in
            try await sut.transcribe(audioURL: XCTUnwrap(audioURL), context: .prose)
        }
        for await _ in failedUploads { break }
        transcription.cancel()

        do {
            _ = try await transcription.value
            XCTFail("Expected transcription to be cancelled")
        } catch is CancellationError {
            XCTAssertEqual(attempts.count, 1)
        }
    }

    func testMissingAudioFileFailsBeforeUpload() async throws {
        try FileManager.default.removeItem(at: audioURL)
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            XCTFail("Must not upload without an audio file")
            return try Self.successResponse(text: "Unexpected")
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected audioFileNotFound")
        } catch TranscriptionError.audioFileNotFound {
            // Expected validation error.
        }
    }

    func testEmptyAudioFileFailsBeforeUpload() async throws {
        try Data().write(to: audioURL)
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            XCTFail("Must not upload an empty audio file")
            return try Self.successResponse(text: "Unexpected")
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected audioFileEmpty")
        } catch TranscriptionError.audioFileEmpty {
            // Expected validation error.
        }
    }

    func testNonTransientUploadErrorDoesNotRetry() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            throw URLError(.userAuthenticationRequired)
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected transcription to fail")
        } catch TranscriptionError.networkError {
            XCTAssertEqual(attempts.count, 1)
        }
    }

    func testHTTPErrorDoesNotRetry() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            return try Self.response(
                statusCode: 401,
                body: #"{"error":{"message":"Invalid API key","type":"invalid_request_error","code":"invalid_api_key"}}"#
            )
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected API request failure")
        } catch let error as TranscriptionError {
            XCTAssertEqual(attempts.count, 1)
            XCTAssertTrue(error.localizedDescription.contains("Server error (401): Invalid API key"))
        }
    }

    func testHTTPErrorWithNumericCodeShowsServerMessage() async throws {
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            try Self.response(
                statusCode: 400,
                body: #"{"error":{"message":"Audio too long","type":"BadRequestError","code":400}}"#
            )
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected API request failure")
        } catch let error as TranscriptionError {
            XCTAssertEqual(error.localizedDescription, "Server error (400): Audio too long")
        }
    }

    func testOfflineUploadRetriesOnceThenFails() async throws {
        let attempts = AttemptCounter()
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            attempts.increment()
            throw URLError(.notConnectedToInternet)
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected network failure")
        } catch TranscriptionError.networkError {
            XCTAssertEqual(attempts.count, 2)
        }
    }

    @MainActor
    func testEmptyCloudTranscriptEndsAsEmptyDictation() async throws {
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            try Self.successResponse(text: "")
        }
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudTranscriptionProviderTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }
        let history = DictationHistoryService(
            cacheDirectory: cacheDirectory,
            transcribe: { try await sut.transcribe(audioURL: $0, context: $1) }
        )
        let id = history.createEntry(audioURL: audioURL, context: .prose)
        history.markTranscriptionFailed(id: id, message: "Previous failure")

        await history.retryTranscription(id: id)

        XCTAssertEqual(history.entries.first?.transcriptionStatus, .empty)
    }

    func testBlankTranscriptIsReturnedAsNoSpeech() async throws {
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            try Self.successResponse(text: " ")
        }

        let text = try await sut.transcribe(audioURL: audioURL, context: .prose)

        XCTAssertEqual(text, "")
    }

    func testGPTTranscribeUsesLanguageArrayAndPreservesTechnicalText() async throws {
        let configuration = CloudTranscriptionConfiguration(
            baseURL: "https://api.openai.com/v1", model: "gpt-transcribe",
            language: "en", temperature: 0
        )
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { configuration }
        ) { request, body in
            XCTAssertEqual(request.url?.path, "/v1/audio/transcriptions")
            let multipart = String(decoding: body, as: UTF8.self)
            XCTAssertTrue(multipart.contains("name=\"languages[]\"\r\n\r\nen"))
            XCTAssertFalse(multipart.contains("name=\"language\""))
            XCTAssertFalse(multipart.contains("name=\"temperature\""))
            return try Self.successResponse(text: "Call foo(bar) with items[0].")
        }

        let text = try await sut.transcribe(audioURL: audioURL, context: .code)
        XCTAssertEqual(text, "Call foo(bar) with items[0].")
    }

    func testAutomaticLanguageDoesNotSendLiteralAutoToLegacyAPI() async throws {
        let configuration = CloudTranscriptionConfiguration(
            baseURL: "https://api.groq.com/openai/v1", model: "whisper-large-v3-turbo",
            language: "auto", temperature: 0
        )
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { configuration }
        ) { _, body in
            let multipart = String(decoding: body, as: UTF8.self)
            XCTAssertFalse(multipart.contains("name=\"language\""))
            XCTAssertFalse(multipart.contains("name=\"languages[]\""))
            return try Self.successResponse(text: "Hello")
        }
        _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
    }

    func testAzureEndpointRetainsItsQuery() throws {
        let configuration = CloudTranscriptionConfiguration(
            baseURL: "https://example.openai.azure.com/openai/deployments/speech/audio/transcriptions?api-version=2024-02-01",
            model: "whisper-1", language: "", temperature: 0
        )
        let endpoint = try configuration.endpoint()
        XCTAssertEqual(endpoint.path, "/openai/deployments/speech/audio/transcriptions")
        XCTAssertEqual(endpoint.query, "api-version=2024-02-01")
    }

    func testEndpointAcceptsAnUppercaseScheme() throws {
        let configuration = CloudTranscriptionConfiguration(
            baseURL: "HTTPS://api.groq.com/openai/v1", model: "whisper-1", language: "", temperature: 0
        )
        XCTAssertEqual(
            try configuration.endpoint().absoluteString,
            "https://api.groq.com/openai/v1/audio/transcriptions"
        )
    }

    func testBlankModelResolvesToTheFallbackForEveryService() {
        XCTAssertEqual(CloudTranscriptionConfiguration.resolvedModelName(""), "whisper-1")
        XCTAssertEqual(CloudTranscriptionConfiguration.resolvedModelName(" \n"), "whisper-1")
        XCTAssertEqual(CloudTranscriptionConfiguration.resolvedModelName(" my-model "), "my-model")
        for baseURL in ["https://api.openai.com/v1", "https://api.groq.com/openai/v1", "http://localhost:8000"] {
            let configuration = CloudTranscriptionConfiguration(
                baseURL: baseURL, model: " ", language: "", temperature: 0
            )
            XCTAssertEqual(configuration.modelName, "whisper-1")
        }
    }

    func testEmptyAddressAndModelUseTheDefaults() throws {
        let empty = CloudTranscriptionConfiguration(baseURL: "", model: "", language: "", temperature: 0)
        let defaults = CloudTranscriptionConfiguration(
            baseURL: CloudTranscriptionConfiguration.defaultBaseURL,
            model: CloudTranscriptionConfiguration.defaultModel,
            language: "", temperature: 0
        )

        XCTAssertEqual(try empty.endpoint(), try defaults.endpoint())
        XCTAssertEqual(try empty.endpoint().absoluteString, "https://api.openai.com/v1/audio/transcriptions")
        XCTAssertEqual(empty.modelName, "whisper-1")
    }

    func testMissingKeychainItemLoadsAsNil() throws {
        XCTAssertNil(try KeychainService.shared.load("CloudTranscriptionProviderTests-\(UUID().uuidString)"))
    }

    func testDeniedKeychainAccessIsNotReportedAsAMissingKey() async throws {
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: { throw KeychainError(status: errSecAuthFailed) },
            configurationProvider: { Self.testConfiguration }
        ) { _, _ in
            XCTFail("Must not upload audio without a key")
            return try Self.successResponse(text: "Unexpected")
        }

        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected a Keychain error")
        } catch let error as KeychainError {
            XCTAssertEqual(error.status, errSecAuthFailed)
            XCTAssertTrue(error.localizedDescription.hasPrefix("Couldn't read the API key from the Keychain"))
        }
    }

    func testInvalidEndpointFailsBeforeUploadingAudio() async throws {
        let configuration = CloudTranscriptionConfiguration(
            baseURL: "file:///tmp/transcriptions", model: "whisper-1",
            language: "", temperature: 0
        )
        let sut = CloudTranscriptionProvider(
            apiKeyProvider: Self.testAPIKey,
            configurationProvider: { configuration }
        ) { _, _ in
            XCTFail("Invalid endpoint must not upload audio")
            return try Self.successResponse(text: "Unexpected")
        }
        do {
            _ = try await sut.transcribe(audioURL: audioURL, context: .prose)
            XCTFail("Expected invalidURL")
        } catch TranscriptionError.invalidURL {
            // Expected validation error.
        }
    }

    private static func successResponse(text: String) throws -> (Data, URLResponse) {
        try response(statusCode: 200, body: #"{"text":"\#(text)"}"#)
    }

    private static func testAPIKey() -> String? {
        "test-api-key"
    }

    private static let testConfiguration = CloudTranscriptionConfiguration(
        baseURL: "https://api.openai.com/v1", model: "whisper-1",
        language: "auto", temperature: 0
    )

    private static func response(statusCode: Int, body: String) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(URL(string: "https://api.openai.com/v1/audio/transcriptions"))
        let response = try XCTUnwrap(HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        ))
        return (Data(body.utf8), response)
    }
}

private final class AttemptCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.withLock { value }
    }

    @discardableResult
    func increment() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }
}
