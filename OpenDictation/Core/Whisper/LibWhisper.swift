import Foundation
import FluidAudio
import os.log
#if canImport(whisper)
import whisper
#endif

/// Thread-safe wrapper for whisper.cpp context.
/// Uses actor pattern to ensure whisper.cpp is only accessed from one thread at a time.
/// Adapted from VoiceInk/Whisper/LibWhisper.swift
actor WhisperContext {
    
    // MARK: - Properties
    
    private nonisolated(unsafe) let context: OpaquePointer
    private let vadModelPath: String?
    
    fileprivate static let logger = Logger.app(category: "WhisperContext")
    
    // MARK: - Settings
    
    /// Language code for transcription (e.g., "en", "auto")
    var language: String = "auto"
    
    /// Initial prompt to guide transcription
    var initialPrompt: String?
    
    /// Temperature for sampling (0 = deterministic, 1 = more variation)
    var temperature: Float = 0.0
    
    /// Whether to translate to English
    var translateToEnglish: Bool = false
    
    // MARK: - Lifecycle
    
    private init(context: OpaquePointer, vadModelPath: String?) {
        self.context = context
        self.vadModelPath = vadModelPath
    }
    
    deinit {
        whisper_free(context)
        Self.logger.debug("Whisper context resources released")
    }
    
    // MARK: - Factory
    
    /// Creates a new WhisperContext by loading a model from the given path.
    static func createContext(path: String) throws -> WhisperContext {
        var params = whisper_context_default_params()
        params.flash_attn = true
        
        guard let context = whisper_init_from_file_with_params(path, params) else {
            logger.error("Failed to load model at \(path)")
            throw WhisperError.modelLoadFailed
        }
        
        let vadModelURL = Bundle.main.url(
            forResource: "ggml-silero-v5.1.2",
            withExtension: "bin",
            subdirectory: "Models"
        )
        if vadModelURL == nil {
            logger.warning("VAD model not found in bundle - VAD will be disabled")
        }
        return WhisperContext(context: context, vadModelPath: vadModelURL?.path)
    }
    
    // MARK: - Configuration
    
    /// Configures transcription parameters.
    /// Must be called before fullTranscribe().
    func configure(
        language: String = "auto",
        temperature: Float = 0.0,
        initialPrompt: String? = nil,
        translateToEnglish: Bool = false
    ) {
        self.language = language
        self.temperature = temperature
        self.initialPrompt = initialPrompt
        self.translateToEnglish = translateToEnglish
    }
    
    // MARK: - Transcription
    
    /// Performs full transcription on the provided audio samples.
    /// - Parameter samples: Float32 audio samples (16kHz, mono)
    func fullTranscribe(samples: [Float]) async throws {
        let cancellationState = WhisperCancellationState()
        try await withTaskCancellationHandler {
            try runFullTranscription(
                samples: samples,
                cancellationState: cancellationState
            )
        } onCancel: {
            cancellationState.cancel()
        }
    }

    private func runFullTranscription(
        samples: [Float],
        cancellationState: WhisperCancellationState
    ) throws {
        let maxThreads = max(1, min(8, cpuCount() - 2))
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)

        // whisper.cpp reads these pointers for the duration of whisper_full.
        // Own their allocations until this function returns.
        let languageBuffer = !language.isEmpty && language != "auto"
            ? OwnedCString(language) : nil
        let promptBuffer = initialPrompt.flatMap { prompt in
            prompt.isEmpty ? nil : OwnedCString(prompt)
        }
        let vadPathBuffer = vadModelPath.map(OwnedCString.init)
        defer {
            languageBuffer?.deallocate()
            promptBuffer?.deallocate()
            vadPathBuffer?.deallocate()
        }
        params.language = languageBuffer.map { UnsafePointer($0.pointer) }
        params.initial_prompt = promptBuffer.map { UnsafePointer($0.pointer) }
        
        // Configure parameters
        params.print_realtime = false
        params.print_progress = false
        params.print_timestamps = false
        params.print_special = false
        params.translate = translateToEnglish
        params.n_threads = Int32(maxThreads)
        params.offset_ms = 0
        params.no_context = true
        params.single_segment = false
        params.temperature = temperature

        params.abort_callback_user_data = Unmanaged.passUnretained(cancellationState).toOpaque()
        params.abort_callback = { userData in
            guard let userData else { return false }
            let state = Unmanaged<WhisperCancellationState>
                .fromOpaque(userData)
                .takeUnretainedValue()
            return state.isCancelled
        }
        
        whisper_reset_timings(context)
        
        // Configure VAD if model is available
        if let vadPathBuffer {
            params.vad = true
            params.vad_model_path = UnsafePointer(vadPathBuffer.pointer)
            
            var vadParams = whisper_vad_default_params()
            vadParams.threshold = 0.50
            vadParams.min_speech_duration_ms = 250
            vadParams.min_silence_duration_ms = 100
            vadParams.max_speech_duration_s = Float.greatestFiniteMagnitude
            vadParams.speech_pad_ms = 30
            vadParams.samples_overlap = 0.1
            params.vad_params = vadParams
        } else {
            params.vad = false
            Self.logger.debug("VAD disabled (no model path)")
        }
        
        // Run transcription
        let status = whisper_full(context, params, samples, Int32(samples.count))
        if cancellationState.isCancelled {
            throw CancellationError()
        }
        guard status == 0 else {
            Self.logger.error("whisper_full failed with status \(status)")
            throw WhisperError.transcriptionFailed
        }
    }
    
    /// Gets the transcription result from the last fullTranscribe call.
    func getTranscription() -> String {
        var transcription = ""
        let segmentCount = whisper_full_n_segments(context)
        
        for i in 0..<segmentCount {
            if let text = whisper_full_get_segment_text(context, i) {
                transcription += String(cString: text)
            }
        }
        
        return transcription
    }
}

// MARK: - Helpers

private func cpuCount() -> Int {
    ProcessInfo.processInfo.processorCount
}

private struct OwnedCString {
    let pointer: UnsafeMutablePointer<CChar>
    private let count: Int

    init(_ string: String) {
        let bytes = Array(string.utf8CString)
        count = bytes.count
        pointer = .allocate(capacity: count)
        bytes.withUnsafeBufferPointer { buffer in
            pointer.initialize(from: buffer.baseAddress!, count: buffer.count)
        }
    }

    func deallocate() {
        pointer.deinitialize(count: count)
        pointer.deallocate()
    }
}

/// Thread-safe state shared with whisper.cpp's C abort callback.
/// `runFullTranscription` keeps it alive until `whisper_full` returns.
final class WhisperCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

// MARK: - Audio Loading

/// Loads any AVFoundation-supported audio file as 16 kHz mono Float32 samples.
func loadAudioSamples(from url: URL) throws -> [Float] {
    let samples: [Float]
    do {
        samples = try AudioConverter().resampleAudioFile(url)
    } catch {
        throw WhisperError.audioLoadFailed
    }

    guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite }) else {
        throw WhisperError.audioLoadFailed
    }

    return samples
}
