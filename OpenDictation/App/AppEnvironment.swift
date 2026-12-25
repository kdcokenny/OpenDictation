import Foundation

enum AppEnvironment {
    /// Uses Apple's standard XCTest environment variable which is most reliable.
    static var isRunningTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }
}
