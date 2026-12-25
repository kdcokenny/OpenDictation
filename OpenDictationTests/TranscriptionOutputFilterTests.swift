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

    func testPreservesHyphenatedWordsThatContainFillers() {
        for text in ["Uh-huh, that works.", "uh-oh, it broke", "mm-hmm"] {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: "en"),
                text
            )
        }
    }

    func testPreservesRealWordsThatLookLikeFillers() {
        let cases = [
            ("The bolt is 5 mm long.", "en"),
            ("Wir treffen uns um 5 Uhr", "de"),
            ("Eu tenho um carro.", "pt")
        ]
        for (text, language) in cases {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: language),
                text
            )
        }
    }

    func testRemovingFillerKeepsSentencePunctuation() {
        let cases = [
            ("We are done, um. Next item.", "We are done. Next item."),
            ("Um. Next item.", "Next item."),
            ("Is it ready, um?", "Is it ready?"),
            ("Wait, um; next.", "Wait; next."),
            ("Stop, uh!", "Stop!")
        ]
        for (text, expected) in cases {
            XCTAssertEqual(
                TranscriptionOutputFilter.filter(text, removeFillerWords: true, language: "en"),
                expected
            )
        }
    }

    func testRemovingAnnotationLeavesNoSpaceBeforePunctuation() {
        XCTAssertEqual(
            TranscriptionOutputFilter.filter("Hello (laughter).", removeFillerWords: false, language: "en"),
            "Hello."
        )
    }
}
