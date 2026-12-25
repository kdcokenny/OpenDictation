import AppKit
import CoreAudio
import os.log

// AudioDeviceDuck is a semi-private CoreAudio API used by FaceTime/Siri for ducking
// It's not in public headers but exists in the framework
@_silgen_name("AudioDeviceDuck")
func AudioDeviceDuck(
    _ inDevice: AudioDeviceID,
    _ inDuckedLevel: Float32,
    _ inStartTime: UnsafePointer<AudioTimeStamp>?,
    _ inRampDuration: Float32
) -> OSStatus

/// Provides audio feedback for dictation events.
///
/// Uses the same sounds as macOS native dictation, bundled from system files.
/// Also handles volume ducking during recording using CoreAudio's AudioDeviceDuck API
/// (same mechanism used by FaceTime/Siri) to lower other audio while our sounds play.
final class AudioFeedbackService {
    
    // MARK: - Logger
    
    private let logger = Logger.app(category: "AudioFeedback")
    
    // MARK: - Constants
    
    private enum VolumeDucking {
        /// Ducked volume level (~10% / -20dB)
        static let duckedLevel: Float32 = 0.1
        /// Normal volume level (full)
        static let normalLevel: Float32 = 1.0
        /// Ramp duration when ducking (quick)
        static let duckRampDuration: Float32 = 0.1
        /// Ramp duration when restoring (smooth transition)
        static let restoreRampDuration: Float32 = 0.3
    }
    
    // MARK: - Sound Players
    
    private var startSound: NSSound?
    private var endSound: NSSound?
    private var errorSound: NSSound?
    
    // MARK: - Volume Ducking State
    
    /// The output device that is currently ducked. Nil while nothing is ducked.
    private var duckedDeviceID: AudioDeviceID?
    
    // MARK: - Initialization
    
    init() {
        startSound = loadSound("begin_record")
        endSound = loadSound("end_record")
        errorSound = loadSound("dictation_error")
    }
    
    // MARK: - Sound Playback
    
    /// Play sound when recording starts.
    func playStartSound() {
        startSound?.play()
    }
    
    /// Play sound when transcription succeeds.
    func playSuccessSound() {
        endSound?.play()
    }
    
    /// Play sound when transcription fails.
    func playErrorSound() {
        errorSound?.play()
    }
    
    /// Play sound when no transcription detected (empty).
    /// Uses system "Tink" sound for a subtle "nothing there" feel.
    func playEmptySound() {
        NSSound(named: "Tink")?.play()
    }
    
    // MARK: - Volume Ducking (using AudioDeviceDuck API)
    
    /// Duck other audio during recording using CoreAudio's AudioDeviceDuck.
    /// This lowers other audio by ~20dB while allowing our sounds to play at full volume.
    /// Call this when recording starts.
    func duckVolume() {
        guard duckedDeviceID == nil else { return }
        
        // The default output can change while the app runs, for example when headphones connect.
        let deviceID = getDefaultOutputDevice()
        let status = AudioDeviceDuck(
            deviceID,
            VolumeDucking.duckedLevel,
            nil,
            VolumeDucking.duckRampDuration
        )
        if status == noErr {
            duckedDeviceID = deviceID
            logger.debug("Volume ducked")
        } else {
            logger.warning("AudioDeviceDuck failed with status \(status)")
        }
    }
    
    /// Restore audio volume after recording ends.
    /// Call this when recording stops (success, error, or cancel).
    func restoreVolume() {
        guard let deviceID = duckedDeviceID else { return }
        
        // A device that has gone away cannot be restored and must not block later ducking.
        duckedDeviceID = nil
        let status = AudioDeviceDuck(
            deviceID,
            VolumeDucking.normalLevel,
            nil,
            VolumeDucking.restoreRampDuration
        )
        if status == noErr {
            logger.debug("Volume restored")
        } else {
            logger.warning("AudioDeviceDuck restore failed with status \(status)")
        }
    }
    
    // MARK: - Private Helpers
    
    private func loadSound(_ name: String) -> NSSound? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "caf", subdirectory: "Sounds"),
              let sound = NSSound(contentsOf: url, byReference: false) else {
            logger.warning("Could not load \(name, privacy: .public).caf")
            return nil
        }
        return sound
    }
    
    /// Get the default output audio device ID
    private func getDefaultOutputDevice() -> AudioDeviceID {
        var deviceID = kAudioObjectUnknown
        var propertySize = UInt32(MemoryLayout<AudioDeviceID>.size)
        
        var propertyAddress = AudioObjectPropertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
        
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &propertySize,
            &deviceID
        )
        
        if status != noErr {
            logger.warning("Failed to get default output device: \(status)")
        }
        
        return deviceID
    }
}
