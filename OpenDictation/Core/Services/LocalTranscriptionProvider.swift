import Foundation
import os.log

/// Local transcription provider using whisper.cpp.
/// Performs offline transcription using the selected Whisper model.
/// Uses actor isolation to meet whisper.cpp constraint: don't access from more than one thread at a time.
/// Adapted from VoiceInk/Services/LocalTranscriptionService.swift
actor LocalTranscriptionProvider: TranscriptionProvider {
    
    // MARK: - Singleton
    
    static let shared = LocalTranscriptionProvider()
    
    // MARK: - Properties
    
    private let logger = Logger.app(category: "LocalTranscriptionProvider")
    
    /// The currently loaded whisper context
    private var whisperContext: WhisperContext?
    
    /// The name of the currently loaded model
    private var loadedModelName: String?
    
    private init() {}
    
    // MARK: - TranscriptionProvider
    
    /// Transcribes the audio file at the given URL using the local Whisper model.
    func transcribe(audioURL: URL, context: ContextProfile) async throws -> String {
        // Use the model the user selected. A missing selection is an actionable error.
        let modelManager = await ModelManager.shared
        try await modelManager.waitForInitialScan()
        try Task.checkCancellation()
        
        guard let selectedModel = await modelManager.selectedModel else {
            logger.error("Selected speech model is not available")
            throw WhisperError.modelNotFound
        }
        
        let modelContext = try loadModel(selectedModel)
        
        // Configure transcription parameters from UserDefaults
        // Use shared "language" key (same as cloud mode) for consistency
        let language = UserDefaults.standard.string(forKey: "language") ?? "auto"
        // Local mode uses deterministic transcription (temperature = 0)
        let temperature: Float = 0.0
        // Use pre-captured context (passed from boundary)
        let initialPrompt = try context.whisperPrompt
        // No translation - user selects language directly
        let translateToEnglish = false
        
        await modelContext.configure(
            language: language,
            temperature: temperature,
            initialPrompt: initialPrompt,
            translateToEnglish: translateToEnglish
        )
        
        // Load audio samples from file
        logger.info("Loading audio from \(audioURL.lastPathComponent)")
        let samples: [Float]
        do {
            samples = try loadAudioSamples(from: audioURL)
        } catch {
            logger.error("Failed to load audio: \(error.localizedDescription)")
            throw WhisperError.audioLoadFailed
        }
        
        guard !samples.isEmpty else {
            logger.error("Audio file produced no samples")
            throw WhisperError.audioLoadFailed
        }
        
        logger.info("Loaded \(samples.count) audio samples, starting transcription")
        
        // Run transcription
        try await modelContext.fullTranscribe(samples: samples)
        
        // Get result
        let rawText = await modelContext.getTranscription()
        
        logger.info("Whisper transcription completed")
        return rawText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    // MARK: - Model Management
    
    /// Returns the loaded context for the model, loading it from disk when needed.
    private func loadModel(_ model: DownloadedModel) throws -> WhisperContext {
        if let whisperContext, loadedModelName == model.name {
            return whisperContext
        }
        
        logger.info("Loading model: \(model.name)")
        
        // Free the old model first so two models are never in memory together.
        releaseContext()
        
        let context = try WhisperContext.createContext(path: model.url.path)
        whisperContext = context
        loadedModelName = model.name
        logger.info("Model \(model.name) loaded successfully")
        return context
    }
    
    /// Drops the current whisper context, which frees its model.
    func releaseContext() {
        whisperContext = nil
        loadedModelName = nil
    }

    /// Loads the selected installed model without changing the selection or downloading.
    func prewarmIfInstalled() async throws {
        let modelManager = await ModelManager.shared
        try await modelManager.waitForInitialScan()
        try Task.checkCancellation()
        guard let selectedModel = await modelManager.selectedModel else {
            throw WhisperError.modelNotFound
        }

        _ = try loadModel(selectedModel)
    }
}
