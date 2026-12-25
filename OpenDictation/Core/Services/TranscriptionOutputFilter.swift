import Foundation

/// Removes known speech-to-text control markers from transcription output.
struct TranscriptionOutputFilter {
    static let removeFillerWordsKey = "removeFillerWords"

    private static let artifactNamePattern = #"(?:blank[_ ]audio|music(?: playing)?|applause|laughter|laughs|inaudible|silence|background noise|noise)"#
    private static let whisperControlNamePattern = #"(?:startoftranscript|endoftext|nospeech|notimestamps|translate|transcribe|[0-9]+(?:\.[0-9]+)?)"#
    private static let fillerWords = [
        "uh", "um", "uhm", "umm", "uhh", "uhhh",
        "ah", "eh", "hmm", "hm", "mmm", "mh", "ehh"
    ]
    /// Languages in which "um" is an ordinary word.
    private static let languagesWhereUmIsAWord: Set<String> = ["de", "pt"]

    /// Applies the user's saved cleanup preference.
    static func filter(_ text: String, language: String, defaults: UserDefaults = .standard) -> String {
        filter(
            text,
            removeFillerWords: defaults.bool(forKey: removeFillerWordsKey),
            language: language
        )
    }

    /// Applies deterministic cleanup without reading storage.
    static func filter(_ text: String, removeFillerWords: Bool, language: String) -> String {
        let annotation = #"(?:\[\s*"# + artifactNamePattern
            + #"\s*\]|\(\s*"# + artifactNamePattern
            + #"\s*\)|\{\s*"# + artifactNamePattern + #"\s*\})"#
        // An annotation directly before punctuation also takes the space before it.
        let annotationPattern = #"(?i)(?:[\t ]*"# + annotation + #"(?=[.,!?;:…])|"# + annotation + ")"
        let controlTokenPattern = #"(?i)<\|"# + whisperControlNamePattern + #"\|>"#
        var result = replacingMatches(in: text, pattern: annotationPattern)
        result = replacingMatches(in: result, pattern: controlTokenPattern)

        if removeFillerWords {
            result = removeFillers(from: result, language: language)
        }

        guard result != text else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return normalizeWhitespace(in: result)
    }

    private static func removeFillers(from text: String, language: String) -> String {
        let alternatives = fillerWords
            .filter { $0 != "um" || !languagesWhereUmIsAWord.contains(language) }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        // A hyphen joins words such as "uh-huh", so it counts as part of the word.
        let filler = #"(?<![\p{L}\p{M}\p{N}_-])(?:"#
            + alternatives
            + #")(?![\p{L}\p{M}\p{N}_-])"#
        let pattern = "(?im)(?:"
            // The filler is the whole sentence: remove its punctuation too.
            + #"(?<=^|[.!?…])(?:[\t ]*"# + filler + #",?)+[.!?…]+"#
            // The filler ends a sentence: keep the punctuation, drop the comma and space before the filler.
            + #"|(?:,?[\t ]*"# + filler + #")+(?=[.!?…;:])"#
            // Anywhere else: drop the filler and the comma after it.
            + "|" + filler + ",?)"
        return replacingMatches(in: text, pattern: pattern)
    }

    private static func replacingMatches(in text: String, pattern: String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            assertionFailure("Invalid transcription cleanup pattern")
            return text
        }

        let range = NSRange(text.startIndex..., in: text)
        return expression.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: ""
        )
    }

    private static func normalizeWhitespace(in text: String) -> String {
        let lines = text.components(separatedBy: .newlines).map { line in
            line.replacingOccurrences(
                of: #"[\t ]{2,}"#,
                with: " ",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespaces)
        }

        return lines
            .joined(separator: "\n")
            .replacingOccurrences(
                of: #"\n{3,}"#,
                with: "\n\n",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
