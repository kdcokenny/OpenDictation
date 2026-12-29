import ApplicationServices

enum AllAppsTrust {
    static var options: CFDictionary? {
        guard let key = constant(named: "kAXTrustedCheckOptionTargetBundleIdentifier"),
              let value = constant(named: "kAXTrustedCheckTargetAllApplications") else { return nil }
        return [key: value] as CFDictionary
    }

    private static func constant(named name: String) -> String? {
        let everyLoadedImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(everyLoadedImage, name) else { return nil }
        return symbol.assumingMemoryBound(to: Unmanaged<CFString>.self).pointee.takeUnretainedValue() as String
    }
}
