import CoreAudio
import Foundation

struct CoreAudioOperationError: LocalizedError, Sendable {
    let operation: String
    let status: OSStatus

    var errorDescription: String? {
        "Core Audio couldn't \(operation) (error \(status))."
    }
}

func checkStatus(_ status: OSStatus, operation: String) throws {
    guard status == noErr else {
        throw CoreAudioOperationError(operation: operation, status: status)
    }
}

extension AudioObjectPropertyAddress {
    init(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) {
        self.init(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
