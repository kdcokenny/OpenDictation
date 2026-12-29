import Foundation

struct SystemWords {
    struct Word {
        let key: String
        let english: String
    }

    static let running = SystemWords(
        table: URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex")
            .appending(path: "Contents/Resources/Localizable.loctable"),
        preferredLanguages: Locale.preferredLanguages
    )

    private let words: [String: String]

    init(table: URL, preferredLanguages: [String]) {
        let languages = (NSDictionary(contentsOf: table) as? [String: Any]) ?? [:]
        let available = languages.compactMap { $0.value is [String: Any] ? $0.key : nil }
        let language = Bundle.preferredLocalizations(from: available, forPreferences: preferredLanguages).first
        self.init(words: language.flatMap { languages[$0] as? [String: Any] } ?? [:])
    }

    init(words: [String: Any]) {
        self.words = words.compactMapValues { $0 as? String }
    }

    subscript(word: Word) -> String {
        words[word.key] ?? word.english
    }
}
