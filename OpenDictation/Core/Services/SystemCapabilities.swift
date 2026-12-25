import Foundation
import Darwin

/// Detects system hardware capabilities for automatic model selection.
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
    
    /// Reads a text value from the kernel, or nil if the name is unknown.
    private static func sysctlString(for name: String) -> String? {
        var byteCount = 0
        guard sysctlbyname(name, nil, &byteCount, nil, 0) == 0 else { return nil }
        
        var bytes = [UInt8](repeating: 0, count: byteCount)
        guard sysctlbyname(name, &bytes, &byteCount, nil, 0) == 0 else { return nil }
        
        // The kernel ends the text with a zero byte.
        return String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
    }
}
