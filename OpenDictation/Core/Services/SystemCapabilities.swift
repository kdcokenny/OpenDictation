import Foundation
import Darwin

/// Detects system hardware capabilities for automatic model selection.
/// Uses sysctlbyname for hardware detection following IINA/Aerial patterns.
/// Reference: https://github.com/iina/iina/blob/develop/iina/Sysctl.swift
struct SystemCapabilities {
    
    /// Cached system capabilities - hardware doesn't change during app lifetime.
    static let current = SystemCapabilities(
        // Reference: https://github.com/huggingface/swift-coreml-diffusers/blob/main/Diffusion/DiffusionApp.swift
        ramGB: Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024)),
        chipGeneration: sysctlString(for: "machdep.cpu.brand_string").flatMap(chipGeneration(fromBrand:))
    )
    
    // MARK: - Properties
    
    /// Installed RAM in whole gibibytes, rounded down.
    let ramGB: Int
    
    /// M-series generation, such as 4 for "Apple M4 Pro". Nil for any other chip.
    let chipGeneration: Int?
    
    // MARK: - Computed Properties
    
    /// Returns the recommended model tier based on hardware capabilities.
    ///
    /// Matrix:
    /// - <8GB RAM: tiny tier
    /// - 8GB + M1/M2: base tier
    /// - 8GB + M3+: large tier
    /// - 16GB+: large tier (unrecognised chips are capped at base)
    var recommendedTier: PredefinedModels.ModelTier {
        if ramGB < 8 {
            return .tiny
        }
        
        // Unknown chip: cap at base tier to be safe
        guard let chipGeneration else {
            return .base
        }
        
        if ramGB < 16 && chipGeneration < 3 {
            return .base
        }
        
        return .large
    }
    
    /// Returns the recommended model based on hardware and user's language setting.
    /// - Parameter language: User's selected language code (e.g., "en", "es", "auto")
    func recommendedModel(forLanguage language: String) -> WhisperModel {
        PredefinedModels.recommendedModel(forLanguage: language, tier: recommendedTier)
    }
    
    // MARK: - Private Detection Methods
    
    /// Reads the M-series generation from a CPU brand string such as "Apple M4 Pro".
    /// Reference: https://github.com/RunanywhereAI/runanywhere-sdks
    static func chipGeneration(fromBrand brand: String) -> Int? {
        guard let match = brand.firstMatch(of: /Apple M(\d+)/) else { return nil }
        return Int(match.1)
    }
    
    /// Reference: https://github.com/iina/iina/blob/develop/iina/Sysctl.swift
    private static func sysctlString(for name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0 else {
            return nil
        }
        
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return nil
        }
        
        return String(cString: value)
    }
}
