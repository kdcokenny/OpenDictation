/// Transcription mode selection.
enum TranscriptionMode: String, CaseIterable {
    case local
    case cloud
    
    var displayName: String {
        switch self {
        case .local: return "On This Mac"
        case .cloud: return "Online"
        }
    }
    
    var description: String {
        switch self {
        case .local: return "Transcribes on your Mac. Works without internet."
        case .cloud: return "Transcribes using a cloud service. Requires internet."
        }
    }
}
