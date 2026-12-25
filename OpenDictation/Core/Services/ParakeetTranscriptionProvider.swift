import FluidAudio
import Foundation
import os.log

/// Offline Parakeet provider fixed to one model version for its full lifetime.
actor ParakeetTranscriptionProvider {
    static let english = ParakeetTranscriptionProvider(version: .v2)
    static let multilingual = ParakeetTranscriptionProvider(version: .v3)

    let version: ParakeetModelVersion

    private let logger = Logger.app(category: "ParakeetTranscriptionProvider")
    private let managerLoader: @Sendable (ParakeetModelVersion) async throws -> AsrManager
    private var asrManager: AsrManager?

    init(
        version: ParakeetModelVersion,
        managerLoader: @escaping @Sendable (ParakeetModelVersion) async throws -> AsrManager
            = ParakeetTranscriptionProvider.loadInstalledManager
    ) {
        self.version = version
        self.managerLoader = managerLoader
    }

    func transcribe(audioURL: URL, context: ContextProfile) async throws -> String {
        try Task.checkCancellation()

        let language = languageHint()
        let manager = try await preparedManager()
        try Task.checkCancellation()

        var decoderState = try TdtDecoderState(
            decoderLayers: version.fluidAudioVersion.decoderLayers
        )
        let result: ASRResult
        do {
            result = try await manager.transcribe(
                audioURL,
                decoderState: &decoderState,
                language: language
            )
        } catch ASRError.invalidAudioData {
            // FluidAudio throws this only for audio shorter than 0.3 s: nothing was said.
            return ""
        }
        try Task.checkCancellation()

        logger.info("Parakeet \(self.version.rawValue) transcription completed")
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func prewarmIfInstalled() async throws {
        _ = try await preparedManager()
    }

    func releaseModels() async {
        asrManager = nil
        await ParakeetModelManager.shared.releasePreparedModels(for: version)
    }

    private func preparedManager() async throws -> AsrManager {
        if let asrManager {
            return asrManager
        }

        let manager = try await managerLoader(version)
        try Task.checkCancellation()
        asrManager = manager
        return manager
    }

    /// Only v3 takes a language hint. The coordinator has already rejected unsupported languages.
    private func languageHint() -> Language? {
        guard version == .v3 else { return nil }
        // "auto" is not a `Language`, so the model detects the language itself.
        return Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "auto")
    }

    private static func loadInstalledManager(
        _ version: ParakeetModelVersion
    ) async throws -> AsrManager {
        let models = try await ParakeetModelManager.shared.modelsIfInstalled(version)
        try Task.checkCancellation()

        let fluidVersion = version.fluidAudioVersion
        let config = ASRConfig(
            tdtConfig: TdtConfig(blankId: fluidVersion.blankId),
            encoderHiddenSize: fluidVersion.encoderHiddenSize
        )
        let manager = AsrManager(config: config)
        try await manager.loadModels(models)
        try Task.checkCancellation()
        return manager
    }
}
