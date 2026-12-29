import Foundation
import os

enum Registration {
    private static let logger = Logger(subsystem: "PermissionFlow", category: "Registration")

    static func forget(_ service: String) async {
        guard let app = Bundle.main.bundleIdentifier else { return }
        let reset = Process()
        reset.executableURL = URL(filePath: "/usr/bin/tccutil")
        reset.arguments = ["reset", service, app]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        do {
            let status = try await reset.exitStatus()
            if status != 0 { logger.error("tccutil reset \(service) ended with \(status)") }
        } catch {
            logger.error("tccutil reset \(service) did not start: \(error)")
        }
    }
}

private extension Process {
    func exitStatus() async throws -> Int32 {
        try await withCheckedThrowingContinuation { continuation in
            terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try run() } catch {
                terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
