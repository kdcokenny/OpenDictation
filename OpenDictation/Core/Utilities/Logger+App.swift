import Foundation
import os.log

extension Logger {
    static func app(category: String) -> Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.opendictation", category: category)
    }
}
