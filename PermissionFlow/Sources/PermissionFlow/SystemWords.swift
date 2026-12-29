import Foundation

struct SystemWords {
    struct Word {
        let key: String
        let english: String
    }

    static let running = SystemWords(preferredLanguages: Locale.preferredLanguages)

    private static let tables = [
        "ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable",
        "ExtensionKit/Extensions/NotificationsSettings.appex/Contents/Resources/Localizable.loctable",
        "Frameworks/LocalAuthentication.framework/Support/coreautha.bundle/Contents/Resources/UIAgent.loctable",
        "Frameworks/Security.framework/Versions/A/Resources/authorization.buttons.loctable"
    ]

    private let words: [String: String]

    init(preferredLanguages: [String]) {
        self.init(words: Self.tables.reduce(into: [:]) { words, table in
            words.merge(Self.words(in: table, preferredLanguages: preferredLanguages)) { first, _ in first }
        })
    }

    init(words: [String: Any]) {
        self.words = words.compactMapValues { $0 as? String }
    }

    subscript(word: Word) -> String {
        words[word.key] ?? word.english
    }

    private static func words(in table: String, preferredLanguages: [String]) -> [String: Any] {
        let languages = NSDictionary(contentsOf: URL(fileURLWithPath: "/System/Library/\(table)")) as? [String: Any] ?? [:]
        let available = languages.compactMap { $0.value is [String: Any] ? $0.key : nil }
        let language = Bundle.preferredLocalizations(from: available, forPreferences: preferredLanguages).first
        return language.flatMap { languages[$0] as? [String: Any] } ?? [:]
    }
}
