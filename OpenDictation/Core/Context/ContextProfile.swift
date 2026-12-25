/// Represents the transcription context - once parsed, this is the trusted state.
/// Follows Law #2: Make Illegal States Unrepresentable
enum ContextProfile: Equatable {
  case code   // IDE, terminal, code editor
  case prose  // Standard apps (Mail, Slack, Notes, etc.)

  /// SF Symbol shown in the notch and in Recent.
  var sfSymbol: String {
    switch self {
    case .code: return "terminal.fill"
    case .prose: return "microphone.fill"
    }
  }

  var displayName: String {
    switch self {
    case .code: return "Code"
    case .prose: return "General"
    }
  }

  /// The initial prompt to bias Whisper transcription for this context.
  /// Includes a bounded list of terms from the personal dictionary when it has any.
  /// Throws when the stored dictionary can't be read.
  var whisperPrompt: String {
    get throws {
      let basePrompt: String
      switch self {
      case .prose:
        // Natural language prompt for proper punctuation/capitalization.
        // Pattern from VoiceInk - a greeting that demonstrates the style.
        basePrompt = "Hello, how are you doing today? I hope you're having a great day."

      case .code:
        // Natural sentence with tech vocabulary for style emulation.
        // Whisper emulates STYLE, not instructions - use real sentences.
        // Pattern from VoiceInk: natural language that demonstrates the style.
        basePrompt = """
          I'm working on TypeScript and Python code with React, NextJS, Supabase, \
          and Vercel. I'll run git pull, git push, use npm and bun, and work with \
          the API, SDK, and CLI. Let me check the useEffect and useState hooks.
          """
      }

      guard let vocabulary = try DictationDictionary.load().promptVocabulary else {
        return basePrompt
      }
      return "\(basePrompt) Vocabulary: \(vocabulary)."
    }
  }
}
