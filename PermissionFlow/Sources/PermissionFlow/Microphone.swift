import AVFoundation

enum Microphone {
    static var decision: Decision {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined: .undecided
        case .authorized: .allowed
        default: .denied
        }
    }

    static func ask() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }
}
