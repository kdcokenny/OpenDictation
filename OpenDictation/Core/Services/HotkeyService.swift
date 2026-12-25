import Foundation
import KeyboardShortcuts

enum DictationActivationMode: String {
    case toggle
    case hold

    static let storageKey = "dictationActivationMode"

    static func current(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .toggle
    }
}

// MARK: - Shortcut Name Registration

extension KeyboardShortcuts.Name {
    /// Global hotkey for toggling dictation (Option+Space by default)
    static let toggleDictation = Self("toggleDictation", default: .init(.space, modifiers: [.option]))
}
