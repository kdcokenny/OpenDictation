import Foundation
import os

enum SystemTool {
    private static let logger = Logger(subsystem: "PermissionFlow", category: "SystemTool")

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) async -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            let status = try await process.exitStatus()
            guard status == 0 else {
                logger.error("\(tool) \(arguments) ended with \(status)")
                return nil
            }
            let data = try output.fileHandleForReading.readToEnd() ?? Data()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            logger.error("\(tool) did not run: \(error)")
            return nil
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
