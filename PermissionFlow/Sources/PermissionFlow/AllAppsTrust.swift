import ApplicationServices

enum AllAppsTrust {
    static func options(prompting: Bool) -> CFDictionary? {
        target.map { [$0.key: $0.value, "AXTrustedCheckOptionPrompt": prompting] as CFDictionary }
    }

    private static var target: (key: String, value: String)? {
        guard let key = constant(named: "kAXTrustedCheckOptionTargetBundleIdentifier"),
              let value = constant(named: "kAXTrustedCheckTargetAllApplications") else { return nil }
        return (key, value)
    }

    private static func constant(named name: String) -> String? {
        let everyLoadedImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(everyLoadedImage, name) else { return nil }
        return symbol.assumingMemoryBound(to: Unmanaged<CFString>.self).pointee.takeUnretainedValue() as String
    }
}
