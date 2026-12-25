import AppKit
import Combine
import Foundation
import os.log

/// A short-lived recovery record for one dictation attempt.
struct DictationHistoryEntry: Identifiable, Equatable {
    enum TranscriptionStatus: Equatable {
        case pending
        case retrying
        case succeeded(String)
        case empty
        case failed(String)
    }

    enum DeliveryStatus: Equatable {
        case notAttempted
        case inserted
        case copiedOnly
        case failed(String)
    }

    let id: UUID
    let createdAt: Date
    var expiresAt: Date
    let audioURL: URL?
    let context: ContextProfile
    var transcriptionStatus: TranscriptionStatus
    var deliveryStatus: DeliveryStatus
    /// The last successful transcript. A failed retry keeps it.
    var transcript: String?

    var isTranscribing: Bool {
        switch transcriptionStatus {
        case .pending, .retrying:
            return true
        case .succeeded, .empty, .failed:
            return false
        }
    }

    var canRetry: Bool {
        guard !isTranscribing else { return false }
        guard let audioURL else { return false }
        return FileManager.default.fileExists(atPath: audioURL.path)
    }
}

/// Session-only owner for recent dictation recovery entries and retained audio files.
@MainActor
final class DictationHistoryService: ObservableObject {

    static let shared = DictationHistoryService()

    private enum Defaults {
        static let maxEntries = 10
        static let timeToLive: TimeInterval = 30 * 60
    }

    @Published private(set) var entries: [DictationHistoryEntry] = []

    private let logger = Logger.app(category: "DictationHistoryService")
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private let maxEntries: Int
    private let timeToLive: TimeInterval
    private let now: () -> Date
    private let transcribe: (URL, ContextProfile) async throws -> String
    private let pasteboard: NSPasteboard
    private let writePasteboardString: (NSPasteboard, String) -> Bool
    private var pruneTask: Task<Void, Never>?

    init(
        cacheDirectory: URL? = nil,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        maxEntries: Int = Defaults.maxEntries,
        timeToLive: TimeInterval = Defaults.timeToLive,
        now: @escaping () -> Date = Date.init,
        transcribe: ((URL, ContextProfile) async throws -> String)? = nil,
        pasteboard: NSPasteboard = .general,
        writePasteboardString: ((NSPasteboard, String) -> Bool)? = nil
    ) {
        self.cacheDirectory = cacheDirectory ?? temporaryDirectory.appendingPathComponent(
            "\(Bundle.main.bundleIdentifier ?? "com.opendictation").Recent",
            isDirectory: true
        )
        self.maxEntries = maxEntries
        self.timeToLive = timeToLive
        self.now = now
        self.transcribe = transcribe ?? {
            try await TranscriptionCoordinator.shared.transcribe(audioURL: $0, context: $1)
        }
        self.pasteboard = pasteboard
        self.writePasteboardString = writePasteboardString ?? {
            $0.setString($1, forType: .string)
        }

        cleanupRetainedAudio()
        if cacheDirectory == nil {
            // v1.2.1 kept recordings in this folder. They stay behind if it crashed.
            removeAudioDirectory(
                temporaryDirectory.appendingPathComponent("OpenDictationRecent", isDirectory: true)
            )
        }
    }

    deinit {
        pruneTask?.cancel()
    }

    /// Creates a history entry with its own copy of the audio. The caller still deletes the original.
    func createEntry(audioURL: URL, context: ContextProfile) -> UUID {
        pruneExpiredEntries()

        let id = UUID()
        let createdAt = now()
        let retainedAudioURL = claimAudio(from: audioURL, id: id)
        let entry = DictationHistoryEntry(
            id: id,
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(timeToLive),
            audioURL: retainedAudioURL,
            context: context,
            transcriptionStatus: .pending,
            deliveryStatus: .notAttempted,
            transcript: nil
        )

        entries.insert(entry, at: 0)
        pruneOverflowEntries()
        schedulePrune()
        return id
    }

    func markRetrying(id: UUID) {
        updateEntry(id: id) { entry in
            entry.expiresAt = now().addingTimeInterval(timeToLive)
            entry.transcriptionStatus = .retrying
            entry.deliveryStatus = .notAttempted
        }
    }

    func markTranscriptionSucceeded(id: UUID, text: String) {
        updateEntry(id: id) { entry in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            entry.expiresAt = now().addingTimeInterval(timeToLive)
            entry.transcript = trimmed.isEmpty ? nil : trimmed
            entry.transcriptionStatus = trimmed.isEmpty ? .empty : .succeeded(trimmed)
        }
    }

    func markTranscriptionFailed(id: UUID, message: String) {
        updateEntry(id: id) { entry in
            entry.expiresAt = now().addingTimeInterval(timeToLive)
            entry.transcriptionStatus = .failed(message)
            entry.deliveryStatus = .notAttempted
        }
    }

    func markDelivery(id: UUID, result: TextDeliveryResult) {
        updateEntry(id: id) { entry in
            switch result {
            case .inserted:
                entry.deliveryStatus = .inserted
            case .copiedOnly:
                entry.deliveryStatus = .copiedOnly
            case .failed(let message):
                entry.deliveryStatus = .failed(message)
            }
        }
    }

    func retryTranscription(id: UUID) async {
        pruneExpiredEntries()

        guard let entry = entries.first(where: { $0.id == id }) else { return }
        guard !entry.isTranscribing else { return }

        guard let audioURL = entry.audioURL,
              fileManager.fileExists(atPath: audioURL.path) else {
            markTranscriptionFailed(id: id, message: "Audio is no longer available.")
            return
        }

        markRetrying(id: id)

        do {
            let text = try await transcribe(audioURL, entry.context)
            markTranscriptionSucceeded(id: id, text: text)
        } catch {
            logger.error("Retry failed: \(error.localizedDescription)")
            markTranscriptionFailed(id: id, message: error.localizedDescription)
        }
    }

    func copyTranscript(id: UUID) -> Bool {
        pruneExpiredEntries()

        guard let text = entries.first(where: { $0.id == id })?.transcript else { return false }

        let snapshot = PasteboardSnapshot(of: pasteboard)
        let changeCount = pasteboard.clearContents()
        guard writePasteboardString(pasteboard, text),
              pasteboard.string(forType: .string) == text else {
            logger.warning("Failed to copy transcript")
            // A newer change count means another app wrote to the clipboard. Leave its contents.
            if pasteboard.changeCount == changeCount, !snapshot.restore(to: pasteboard) {
                logger.error("Failed to restore clipboard contents")
            }
            return false
        }

        return true
    }

    func discardEntry(id: UUID) {
        removeEntries { $0.id == id }
        schedulePrune()
    }

    func pruneExpiredEntries() {
        let currentDate = now()
        removeEntries { entry in
            !entry.isTranscribing && entry.expiresAt <= currentDate
        }
        schedulePrune()
    }

    func cleanupRetainedAudio() {
        entries.removeAll()
        removeAudioDirectory(cacheDirectory)
        schedulePrune()
    }

    private func removeAudioDirectory(_ directory: URL) {
        do {
            if fileManager.fileExists(atPath: directory.path) {
                try fileManager.removeItem(at: directory)
            }
        } catch {
            logger.warning("Failed to clean recent audio cache: \(error.localizedDescription)")
        }
    }

    private func updateEntry(id: UUID, update: (inout DictationHistoryEntry) -> Void) {
        pruneExpiredEntries()

        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        update(&entries[index])
        schedulePrune()
    }

    private func claimAudio(from sourceURL: URL, id: UUID) -> URL? {
        ensureCacheDirectory()

        let destinationURL = cacheDirectory
            .appendingPathComponent(id.uuidString)
            .appendingPathExtension(sourceURL.pathExtension.isEmpty ? "wav" : sourceURL.pathExtension)

        do {
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
            return destinationURL
        } catch {
            logger.warning("Failed to claim audio for Recent: \(error.localizedDescription)")
            return nil
        }
    }

    private func pruneOverflowEntries() {
        while entries.count > maxEntries {
            let index = entries.lastIndex(where: { !$0.isTranscribing }) ?? entries.count - 1
            let removed = entries.remove(at: index)
            deleteAudio(for: removed)
        }
    }

    private func removeEntries(where shouldRemove: (DictationHistoryEntry) -> Bool) {
        let removed = entries.filter(shouldRemove)
        removed.forEach(deleteAudio)
        entries.removeAll(where: shouldRemove)
    }

    private func deleteAudio(for entry: DictationHistoryEntry) {
        guard let audioURL = entry.audioURL,
              fileManager.fileExists(atPath: audioURL.path) else { return }

        do {
            try fileManager.removeItem(at: audioURL)
        } catch {
            logger.warning("Failed to delete recent audio: \(error.localizedDescription)")
        }
    }

    private func ensureCacheDirectory() {
        do {
            try fileManager.createDirectory(
                at: cacheDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            logger.warning("Failed to create recent audio cache: \(error.localizedDescription)")
        }
    }

    private func schedulePrune() {
        pruneTask?.cancel()

        guard let nextExpiration = entries
            .filter({ !$0.isTranscribing })
            .map(\.expiresAt)
            .min() else {
            pruneTask = nil
            return
        }

        let delay = max(0, nextExpiration.timeIntervalSince(now()))
        pruneTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.pruneExpiredEntries()
        }
    }
}
