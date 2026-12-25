import Foundation
import FluidAudio
import os.log
import whisper

/// Thread-safe wrapper for whisper.cpp context.
/// Uses actor pattern to ensure whisper.cpp is only accessed from one thread at a time.
/// Adapted from VoiceInk/Whisper/LibWhisper.swift
actor WhisperContext {
    
    // MARK: - Properties
    
    private nonisolated(unsafe) let context: OpaquePointer
    private let vadModelPath: String?
    
    fileprivate static let logger = Logger.app(category: "WhisperContext")
    
    // MARK: - Lifecycle
    
    private init(context: OpaquePointer, vadModelPath: String?) {
        self.context = context
        self.vadModelPath = vadModelPath
    }
    
    deinit {
        whisper_free(context)
        Self.logger.debug("Whisper context resources released")
    }
    
    static func createContext(path: String) throws -> WhisperContext {
        // The app keeps its model loaded until it exits. Since 1.8.3, ggml aborts at exit if a loaded
        // model still has Metal residency sets. ggml reads this when it first creates the Metal device.
        setenv("GGML_METAL_NO_RESIDENCY", "1", 1)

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
    
    // MARK: - Transcription
    
    /// Performs full transcription on the provided audio samples.
    /// - Parameters:
    ///   - samples: Float32 audio samples (16kHz, mono)
    ///   - language: Language code such as "en". Pass "auto" to detect the language.
    ///   - initialPrompt: Optional text that guides the transcription style
    func fullTranscribe(samples: [Float], language: String, initialPrompt: String?) async throws {
        let cancellationState = WhisperCancellationState()
        try await withTaskCancellationHandler {
            try runFullTranscription(
                samples: samples,
                language: language,
                initialPrompt: initialPrompt,
                cancellationState: cancellationState
            )
        } onCancel: {
            cancellationState.cancel()
        }
    }

    private func runFullTranscription(
        samples: [Float],
        language: String,
        initialPrompt: String?,
        cancellationState: WhisperCancellationState
    ) throws {
        let maxThreads = max(1, min(8, ProcessInfo.processInfo.processorCount - 2))
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)

        // whisper.cpp reads these pointers for the duration of whisper_full.
        // Own their allocations until this function returns.
        let languageBuffer = language.isEmpty || language == "auto" ? nil : strdup(language)
        let promptBuffer = initialPrompt.flatMap { $0.isEmpty ? nil : strdup($0) }
        let vadPathBuffer = vadModelPath.flatMap { strdup($0) }
        defer {
            free(languageBuffer)
            free(promptBuffer)
            free(vadPathBuffer)
        }
        params.language = UnsafePointer(languageBuffer)
        params.initial_prompt = UnsafePointer(promptBuffer)
        
        params.print_realtime = false
        params.print_progress = false
        params.print_timestamps = false
        params.print_special = false
        params.translate = false
        params.n_threads = Int32(maxThreads)
        params.offset_ms = 0
        params.no_context = true
        params.single_segment = false
        params.temperature = 0.0

        params.abort_callback_user_data = Unmanaged.passUnretained(cancellationState).toOpaque()
        params.abort_callback = { userData in
            guard let userData else { return false }
            let state = Unmanaged<WhisperCancellationState>
                .fromOpaque(userData)
                .takeUnretainedValue()
            return state.isCancelled
        }
        
        if let vadPathBuffer {
            params.vad = true
            params.vad_model_path = UnsafePointer(vadPathBuffer)
            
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

/// Thread-safe state shared with whisper.cpp's C abort callback.
/// `runFullTranscription` keeps it alive until `whisper_full` returns.
final class WhisperCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    func cancel() {
        lock.withLock { cancelled = true }
    }
}

// MARK: - Audio Loading

/// Loads any AVFoundation-supported audio file as 16 kHz mono Float32 samples.
func loadAudioSamples(from url: URL) throws -> [Float] {
    let samples: [Float]
    do {
        samples = try AudioConverter().resampleAudioFile(url)
    } catch {
        WhisperContext.logger.error("Failed to load audio: \(error.localizedDescription)")
        throw WhisperError.audioLoadFailed
    }

    guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite }) else {
        throw WhisperError.audioLoadFailed
    }

    return samples
}
