import Foundation
import XCTest
@testable import OpenDictation

final class DictationDictionaryTests: XCTestCase {
    func testLiteralReplacementUsesWordBoundariesAndPreservesPunctuation() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "open ai", replacement: "OpenAI")
        ])

        XCTAssertEqual(
            try dictionary.apply(to: "Try open ai, then open airway."),
            "Try OpenAI, then open airway."
        )
    }

    func testLongestReplacementWinsAtSamePosition() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "New", replacement: "Old"),
            .init(source: "New York", replacement: "NYC")
        ])

        XCTAssertEqual(try dictionary.apply(to: "New York and New"), "NYC and Old")
    }

    func testReplacementsDoNotCascade() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "alpha", replacement: "beta"),
            .init(source: "beta", replacement: "gamma")
        ])

        XCTAssertEqual(try dictionary.apply(to: "alpha beta"), "beta gamma")
    }

    func testReplacementTreatsDollarSignLiterally() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "price", replacement: "$5")
        ])

        XCTAssertEqual(try dictionary.apply(to: "The price changed."), "The $5 changed.")
    }

    func testReplacementSupportsUnicodeBoundaries() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "café", replacement: "Café du Monde")
        ])

        XCTAssertEqual(
            try dictionary.apply(to: "A café, not caféé or écafé."),
            "A Café du Monde, not caféé or écafé."
        )
    }

    func testPunctuationTermDoesNotMatchInsideLongerIdentifier() throws {
        let dictionary = try DictationDictionary(replacements: [
            .init(source: "C++", replacement: "cplusplus")
        ])

        XCTAssertEqual(
            try dictionary.apply(to: "C++ and C++17"),
            "cplusplus and C++17"
        )
    }

    func testDuplicateVocabularyFailsCaseInsensitively() {
        XCTAssertThrowsError(try DictationDictionary(vocabulary: ["OpenAI", "openai"])) {
            XCTAssertEqual(
                $0 as? DictationDictionary.ValidationError,
                .duplicateVocabularyEntry("openai")
            )
        }
    }

    func testEmptyReplacementSourceFailsValidation() {
        XCTAssertThrowsError(try DictationDictionary(replacements: [
            .init(source: "", replacement: "OpenAI")
        ])) {
            XCTAssertEqual(
                $0 as? DictationDictionary.ValidationError,
                .emptyReplacementSource
            )
        }
    }

    func testDuplicateReplacementSourceFailsCaseInsensitively() {
        XCTAssertThrowsError(try DictationDictionary(replacements: [
            .init(source: "open ai", replacement: "OpenAI"),
            .init(source: "Open AI", replacement: "OPENAI")
        ])) {
            XCTAssertEqual(
                $0 as? DictationDictionary.ValidationError,
                .duplicateReplacementSource("Open AI")
            )
        }
    }

    func testSaveAndLoadRoundTrip() throws {
        let suiteName = "DictationDictionaryTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let dictionary = try DictationDictionary(
            vocabulary: ["Parakeet", "María"],
            replacements: [.init(source: "pair a keet", replacement: "Parakeet")]
        )

        try dictionary.save(to: defaults)

        XCTAssertEqual(try DictationDictionary.load(from: defaults), dictionary)
    }

    func testCorruptStorageFailsLoudly() throws {
        let suiteName = "DictationDictionaryTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: DictationDictionary.storageKey)

        XCTAssertThrowsError(try DictationDictionary.load(from: defaults)) {
            XCTAssertTrue($0 is DictationDictionary.StorageError)
        }
    }

    func testContextPromptIncludesStoredVocabulary() throws {
        let defaults = UserDefaults.standard
        let previousValue = defaults.object(forKey: DictationDictionary.storageKey)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: DictationDictionary.storageKey)
            } else {
                defaults.removeObject(forKey: DictationDictionary.storageKey)
            }
        }
        let dictionary = try DictationDictionary(vocabulary: ["Parakeet", "María"])
        try dictionary.save()

        let prompt = try ContextProfile.prose.whisperPrompt

        XCTAssertTrue(prompt.contains("Vocabulary: Parakeet, María."))
    }

    func testContextPromptFailsWhenStoredDictionaryIsCorrupt() {
        let defaults = UserDefaults.standard
        let previousValue = defaults.object(forKey: DictationDictionary.storageKey)
        defer { defaults.set(previousValue, forKey: DictationDictionary.storageKey) }
        defaults.set(Data("not-json".utf8), forKey: DictationDictionary.storageKey)

        XCTAssertThrowsError(try ContextProfile.prose.whisperPrompt) {
            XCTAssertTrue($0 is DictationDictionary.StorageError)
        }
    }

    @MainActor
    func testVocabularyTextAcceptsWindowsLineEndings() throws {
        let entries = DictionarySettingsView.vocabularyEntries(in: "Alpha\r\nBeta\nGamma\r\n")

        XCTAssertEqual(entries, ["Alpha", "Beta", "Gamma"])
        XCTAssertNoThrow(try DictationDictionary(vocabulary: entries))
        XCTAssertEqual(DictionarySettingsView.vocabularyEntries(in: " \r\n"), [])
    }

    @MainActor
    func testVocabularyTextStillRejectsBlankLines() {
        let entries = DictionarySettingsView.vocabularyEntries(in: "Alpha\r\n\r\nBeta")

        XCTAssertThrowsError(try DictationDictionary(vocabulary: entries)) {
            XCTAssertEqual($0 as? DictationDictionary.ValidationError, .emptyVocabularyEntry)
        }
    }

    func testPromptVocabularyIsCapped() throws {
        let terms = (1...60).map { "term\($0)" }
        let dictionary = try DictationDictionary(vocabulary: terms)

        XCTAssertEqual(dictionary.promptVocabulary, terms.prefix(50).joined(separator: ", "))
    }

    func testPromptVocabularyIsCappedByCharacterCount() throws {
        let terms = ["a", "b", "c", "d"].map { String(repeating: $0, count: 150) }
        let dictionary = try DictationDictionary(vocabulary: terms)

        XCTAssertEqual(dictionary.promptVocabulary, terms.prefix(3).joined(separator: ", "))
    }
}
