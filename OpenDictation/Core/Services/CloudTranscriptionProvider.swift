import Foundation
import os.log

/// Errors that can occur during transcription.
enum TranscriptionError: Error, LocalizedError {
    case apiKeyMissing
    case invalidURL
    case invalidConfiguration(String)
    case audioFileNotFound
    case audioFileEmpty
    case networkError(Error)
    case transcriptionTimedOut
    case apiRequestFailed(statusCode: Int, message: String)
    case invalidResponse
    
    var errorDescription: String? {
        switch self {
        case .apiKeyMissing:
            return "No API key. Add one in Settings."
        case .invalidConfiguration(let message):
            return message
        case .invalidURL:
            return "The server address isn't valid."
        case .audioFileNotFound:
            return "Audio file not found."
        case .audioFileEmpty:
            return "Audio file is empty."
        case .networkError(let error):
            return "Couldn't connect: \(error.localizedDescription)"
        case .transcriptionTimedOut:
            return "Transcription timed out."
        case .apiRequestFailed(let statusCode, let message):
            return "Server error (\(statusCode)): \(message)"
        case .invalidResponse:
            return "Received an unexpected response from the server."
        }
    }
}

/// Cloud transcription provider using OpenAI-compatible APIs.
///
/// Supports:
/// - OpenAI Whisper API (default)
/// - Groq (https://api.groq.com/openai/v1)
/// - Any OpenAI-compatible transcription endpoint
///
/// Configuration is read from UserDefaults (baseURL, model, temperature, language)
/// and Keychain (API key).
final class CloudTranscriptionProvider: TranscriptionProvider, Sendable {

    typealias UploadHandler = @Sendable (URLRequest, Data) async throws -> (Data, URLResponse)
    typealias APIKeyProvider = @Sendable () throws -> String?
    
    // MARK: - Singleton
    
    static let shared: CloudTranscriptionProvider = {
        let session = makeSession()
        return CloudTranscriptionProvider(
            apiKeyProvider: { try KeychainService.shared.load(KeychainService.Key.apiKey) },
            configurationProvider: { .load() },
            uploadHandler: { request, body in try await session.upload(for: request, from: body) }
        )
    }()
    
    // MARK: - Logger
    
    private let logger = Logger.app(category: "CloudTranscriptionProvider")

    private let apiKeyProvider: APIKeyProvider
    private let uploadHandler: UploadHandler
    private let configurationProvider: @Sendable () -> CloudTranscriptionConfiguration

    init(
        apiKeyProvider: @escaping APIKeyProvider,
        configurationProvider: @escaping @Sendable () -> CloudTranscriptionConfiguration,
        uploadHandler: @escaping UploadHandler
    ) {
        self.apiKeyProvider = apiKeyProvider
        self.uploadHandler = uploadHandler
        self.configurationProvider = configurationProvider
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 600
        // Fail at once when offline. Waiting would block every later dictation.
        config.waitsForConnectivity = false
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        return URLSession(configuration: config)
    }
    
    // MARK: - Public API
    
    /// Transcribes the audio file at the given URL.
    ///
    /// - Parameters:
    ///   - audioURL: URL to the recorded WAV file.
    ///   - context: The pre-captured context profile.
    /// - Returns: The transcribed text.
    /// - Throws: `TranscriptionError` if transcription fails.
    func transcribe(audioURL: URL, context: ContextProfile) async throws -> String {
        try Task.checkCancellation()
        let configuration = configurationProvider()
        let url = try configuration.endpoint()
        guard (0...1).contains(configuration.temperature) else {
            throw TranscriptionError.invalidConfiguration("Temperature must be between 0 and 1.")
        }

        // Get API key from the configured credential source.
        let apiKey = try apiKeyProvider()?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let apiKey,
              !apiKey.isEmpty else {
            logger.error("API key is missing")
            throw TranscriptionError.apiKeyMissing
        }
        
        let audioData: Data
        do {
            audioData = try Data(contentsOf: audioURL)
        } catch {
            logger.error("Failed to read audio file \(audioURL.path): \(error.localizedDescription)")
            throw TranscriptionError.audioFileNotFound
        }
        guard !audioData.isEmpty else {
            logger.error("Audio file is empty: \(audioURL.path)")
            throw TranscriptionError.audioFileEmpty
        }
        
        logger.info("Starting transcription for file: \(audioURL.lastPathComponent) (\(audioData.count) bytes)")
        
        // Create multipart form data
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        
        // Azure uses "api-key" header, OpenAI uses "Authorization: Bearer"
        if let host = url.host, host.hasSuffix(".openai.azure.com") {
            request.setValue(apiKey, forHTTPHeaderField: "api-key")
        } else {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        
        // Build multipart body
        let body = try buildMultipartBody(
            boundary: boundary,
            audioData: audioData,
            audioFileName: audioURL.lastPathComponent,
            context: context,
            configuration: configuration
        )
        
        // Make the request using upload API (better for large files)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await uploadWithRetry(request: request, body: body)
        } catch {
            if Task.isCancelled || isCancellation(error) {
                throw CancellationError()
            }
            throw mapNetworkError(error)
        }
        
        // Check HTTP status
        guard let httpResponse = response as? HTTPURLResponse else {
            logger.error("Invalid HTTP response")
            throw TranscriptionError.invalidResponse
        }
        
        // Check for success status codes (200-299)
        guard (200...299).contains(httpResponse.statusCode) else {
            let errorMessage = parseErrorMessage(from: data) ?? "Unknown error"
            logger.error("API request failed with status \(httpResponse.statusCode): \(errorMessage)")
            throw TranscriptionError.apiRequestFailed(statusCode: httpResponse.statusCode, message: errorMessage)
        }
        
        // Parse response
        let whisperResponse: WhisperResponse
        do {
            whisperResponse = try JSONDecoder().decode(WhisperResponse.self, from: data)
        } catch {
            logger.error("Failed to decode response: \(error.localizedDescription)")
            throw TranscriptionError.invalidResponse
        }
        
        logger.info("Cloud transcription completed")
        
        // Clean and return text
        return whisperResponse.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Upload Retry

    private func uploadWithRetry(request: URLRequest, body: Data) async throws -> (Data, URLResponse) {
        do {
            return try await uploadHandler(request, body)
        } catch let error as URLError where !Task.isCancelled && isTransientNetworkError(error) {
            // A lost upload response may already have reached the server. Keep this
            // to one retry unless the transcription endpoint supports idempotency.
            logger.warning("Retrying cloud upload after URLError \(error.code.rawValue): \(error.localizedDescription)")
            try await Task.sleep(for: .milliseconds(500))
            return try await uploadHandler(request, body)
        }
    }

    private func isTransientNetworkError(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut,
             .networkConnectionLost,
             .notConnectedToInternet,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed:
            return true
        default:
            return false
        }
    }

    private func mapNetworkError(_ error: Error) -> TranscriptionError {
        logger.error("Cloud upload failed (code \((error as NSError).code)): \(error.localizedDescription)")
        if (error as? URLError)?.code == .timedOut {
            return .transcriptionTimedOut
        }

        return .networkError(error)
    }

    private func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }

        return (error as? URLError)?.code == .cancelled
    }

    // MARK: - Error Parsing
    
    /// Attempts to parse an error message from the API response body.
    private func parseErrorMessage(from data: Data) -> String? {
        // Try OpenAI error format
        if let errorResponse = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
            return errorResponse.error.message
        }
        
        // Try plain text
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return text.prefix(200).description
        }
        
        return nil
    }
    
    // MARK: - Multipart Form Data
    
    private func buildMultipartBody(boundary: String, audioData: Data, audioFileName: String, context: ContextProfile, configuration: CloudTranscriptionConfiguration) throws -> Data {
        var body = Data()
        let crlf = "\r\n"
        
        func appendString(_ string: String) {
            body.append(Data(string.utf8))
        }
        
        func appendField(_ name: String, _ value: String) {
            appendString("--\(boundary)\(crlf)")
            appendString("Content-Disposition: form-data; name=\"\(name)\"\(crlf)\(crlf)")
            appendString("\(value)\(crlf)")
        }
        
        // File field
        appendString("--\(boundary)\(crlf)")
        appendString("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioFileName)\"\(crlf)")
        appendString("Content-Type: audio/wav\(crlf)\(crlf)")
        body.append(audioData)
        appendString(crlf)
        
        appendField("model", configuration.modelName)
        
        // Response format field (ensures JSON response)
        appendField("response_format", "json")
        
        // GPT-Transcribe uses language arrays and does not accept the legacy temperature field.
        if !configuration.usesLanguageArray {
            appendField("temperature", "\(configuration.temperature)")
        }

        if let language = configuration.languageHint {
            appendField(configuration.usesLanguageArray ? "languages[]" : "language", language)
        }

        appendField("prompt", try context.whisperPrompt)
        
        // Closing boundary
        appendString("--\(boundary)--\(crlf)")
        
        return body
    }
    
}

// MARK: - Response Models

/// OpenAI Whisper API response.
private struct WhisperResponse: Codable {
    let text: String
}

/// OpenAI API error response.
private struct APIErrorResponse: Codable {
    let error: APIError
    
    struct APIError: Codable {
        let message: String
    }
}
