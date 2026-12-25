import Foundation
import XCTest
@testable import OpenDictation

final class TranscriptionOutputFilterTests: XCTestCase {
    func testRemovesKnownArtifactAnnotations() {
        let text = "Hello [BLANK_AUDIO] (music) {inaudible} world"

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
            "Hello world"
        )
    }

    func testRemovesWhisperControlTokens() {
        let text = "<|startoftranscript|>Hello<|12.50|> world<|endoftext|>"

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
            "Hello world"
        )
    }

    func testPreservesValidDelimitedTextAndXML() {
        let text = "Jane (CEO) uses [María], Array[String], {braces}, and <person>María</person>."

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
            text
        )
    }

    func testPreservesFillersWhenRemovalIsDisabled() {
        let text = "Um, I think, uh, this works."

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
            text
        )
    }

    func testStoredPreferenceDefaultsToPreservingFillers() throws {
        let suiteName = "TranscriptionOutputFilterTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(
            TranscriptionOutputFilter.filter("Um, keep this.", language: "en", defaults: defaults),
            "Um, keep this."
        )
    }

    func testStoredPreferenceEnablesFillerRemoval() throws {
        let suiteName = "TranscriptionOutputFilterTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: TranscriptionOutputFilter.removeFillerWordsKey)

        XCTAssertEqual(
            TranscriptionOutputFilter.filter("Um, remove this.", language: "en", defaults: defaults),
            "remove this."
        )
    }

    func testRemovesFillersWhenEnabledWithoutMatchingInsideWords() {
        let text = "Um, the album and hummus, uh, remain."

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: "en"),
            "the album and hummus, remain."
        )
    }

    func testPreservesMultilineIndentationWhenNoCleanupMatches() {
        let text = "First line\n    indented with spaces\n\tindented with a tab"

        XCTAssertEqual(
            TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
            text
        )
    }

    func testFillerRemovalPreservesHyphenatedAndRealWords() {
        let cases = [
            ("Uh-huh, that works.", "en"),
            ("uh-oh, it broke", "en"),
            ("mm-hmm", "en"),
            ("um- I think so", "en"),
            ("The bolt is 5 mm long.", "en"),
            ("Wir treffen uns um 5 Uhr.", "de"),
            ("Eu tenho um carro.", "pt")
        ]
        for (text, language) in cases {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: language),
                text
            )
        }
    }

    func testFillerRemovalKeepsSentencePunctuation() {
        let cases = [
            ("We are done, um. Next item.", "We are done. Next item."),
            ("We are done, um, uh. Next.", "We are done. Next."),
            ("Is it ready, um?", "Is it ready?"),
            ("Stop, uh!", "Stop!"),
            ("Um. Next item.", "Next item."),
            ("Done. Uh, um. Next.", "Done. Next."),
            ("Um... I think so.", "I think so."),
            ("Hmm?", ""),
            ("Wait, um; next.", "Wait; next."),
            ("I think, um", "I think"),
            ("First, uh\nsecond", "First\nsecond")
        ]
        for (text, expected) in cases {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: "en"),
                expected,
                text
            )
        }
    }

    func testAutomaticLanguageRemovesUm() {
        XCTAssertEqual(
            TranscriptionOutputFilter.filter("Um, yes.", removeFillerWords: true, language: "auto"),
            "yes."
        )
    }

    func testMarkerRemovalLeavesNoSpaceBeforePunctuation() {
        let cases = [
            ("Hello (laughter). Wait (music), go.", "Hello. Wait, go."),
            ("Hello (laughter)… Go.", "Hello… Go."),
            ("Hello <|nospeech|>.", "Hello."),
            ("Ça va ?", "Ça va ?")
        ]
        for (text, expected) in cases {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: false, language: "en"),
                expected
            )
        }
    }
}
