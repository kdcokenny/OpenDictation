import Foundation

/// Represents a downloadable Whisper model for local transcription.
/// Adapted from VoiceInk/Models/TranscriptionModel.swift
struct WhisperModel: Sendable {
    
    /// Internal name (e.g., "ggml-tiny.en")
    let name: String
    
    /// Human-readable size (e.g., "75 MB")
    let size: String
    
    /// Download URL from Hugging Face
    let downloadURL: String

    /// Expected byte count from the pinned Hugging Face LFS object.
    let expectedByteCount: Int64

    /// SHA-256 digest from the pinned Hugging Face LFS object.
    let sha256: String
    
    let isMultilingual: Bool
    
    /// Whether this model came from the app bundle (vs downloaded)
    var isBundled: Bool = false
    
    // MARK: - Computed Properties
    
    var filename: String {
        "\(name).bin"
    }
    
    /// Multilingual models support every language in `WhisperLanguages.all`.
    /// English-only models (.en suffix) only support English.
    /// - Parameter languageCode: ISO 639-1 code (e.g., "en", "es") or "auto"
    func supportsLanguage(_ languageCode: String) -> Bool {
        if languageCode == "auto" {
            return true
        }
        return isMultilingual ? WhisperLanguages.all[languageCode] != nil : languageCode == "en"
    }
}

struct DownloadedModel: Sendable {
    let name: String
    let url: URL
}

enum WhisperLanguages {
    
    /// Languages accepted for multilingual models; a subset of what whisper.cpp supports.
    static let all: [String: String] = [
        "auto": "Auto-detect",
        "af": "Afrikaans",
        "ar": "Arabic",
        "be": "Belarusian",
        "bg": "Bulgarian",
        "bn": "Bengali",
        "ca": "Catalan",
        "cs": "Czech",
        "cy": "Welsh",
        "da": "Danish",
        "de": "German",
        "el": "Greek",
        "en": "English",
        "es": "Spanish",
        "et": "Estonian",
        "fa": "Persian",
        "fi": "Finnish",
        "fr": "French",
        "gl": "Galician",
        "gu": "Gujarati",
        "he": "Hebrew",
        "hi": "Hindi",
        "hr": "Croatian",
        "hu": "Hungarian",
        "id": "Indonesian",
        "is": "Icelandic",
        "it": "Italian",
        "ja": "Japanese",
        "kk": "Kazakh",
        "ko": "Korean",
        "lt": "Lithuanian",
        "lv": "Latvian",
        "mk": "Macedonian",
        "ml": "Malayalam",
        "mr": "Marathi",
        "ms": "Malay",
        "mt": "Maltese",
        "ne": "Nepali",
        "nl": "Dutch",
        "no": "Norwegian",
        "pl": "Polish",
        "pt": "Portuguese",
        "ro": "Romanian",
        "ru": "Russian",
        "sk": "Slovak",
        "sl": "Slovenian",
        "sq": "Albanian",
        "sr": "Serbian",
        "sv": "Swedish",
        "sw": "Swahili",
        "ta": "Tamil",
        "te": "Telugu",
        "th": "Thai",
        "tl": "Tagalog",
        "tr": "Turkish",
        "uk": "Ukrainian",
        "ur": "Urdu",
        "vi": "Vietnamese",
        "zh": "Chinese"
    ]
}
