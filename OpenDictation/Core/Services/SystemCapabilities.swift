import Foundation
import Darwin

/// Detects system hardware capabilities for automatic model selection.
/// Uses sysctlbyname for hardware detection following IINA/Aerial patterns.
/// Reference: https://github.com/iina/iina/blob/develop/iina/Sysctl.swift
struct SystemCapabilities {
    
    // MARK: - Singleton
    
    /// Cached system capabilities - hardware doesn't change during app lifetime.
    /// Pattern: ProcessInfo.processInfo, FileManager.default
    static let current = detect()
    
    // MARK: - Properties
    
    /// System RAM in gigabytes (rounded)
    let ramGB: Int
    
    /// M-series generation, such as 4 for "Apple M4 Pro". Nil for any other chip.
    let chipGeneration: Int?
    
    // MARK: - Computed Properties
    
    /// Returns the recommended model tier based on hardware capabilities.
    /// Separates hardware capability from language selection for flexibility.
    ///
    /// Matrix:
    /// - <8GB RAM: tiny tier
    /// - 8GB + M1/M2: base tier
    /// - 8GB + M3+: large tier
    /// - 16GB+: large tier
    var recommendedTier: PredefinedModels.ModelTier {
        // Under 8GB: tiny tier
        if ramGB < 8 {
            return .tiny
        }
        
        // Unknown chip: cap at base tier to be safe
        guard let chipGeneration else {
            return .base
        }
        
        // 8GB with M1/M2: base tier
        if ramGB < 16 && chipGeneration < 3 {
            return .base
        }
        
        // 8GB with M3+ or 16GB+: large tier
        return .large
    }
    
    /// Returns the recommended model name based on hardware and user's language setting.
    /// - Parameter language: User's selected language code (e.g., "en", "es", "auto")
    /// - Returns: Model name optimized for this language and hardware
    func recommendedModelName(forLanguage language: String) -> String {
        let model = PredefinedModels.recommendedModel(forLanguage: language, tier: recommendedTier)
        return model.name
    }
    
    // MARK: - Factory Method
    
    /// Detects current system capabilities.
    /// - Returns: SystemCapabilities with detected RAM and chip.
    static func detect() -> SystemCapabilities {
        let ramGB = detectRAM()
        let brand = sysctlString(for: "machdep.cpu.brand_string")
        
        return SystemCapabilities(
            ramGB: ramGB,
            chipGeneration: brand.flatMap(chipGeneration(fromBrand:))
        )
    }
    
    // MARK: - Private Detection Methods
    
    /// Detects system RAM in gigabytes.
    /// Reference: https://github.com/huggingface/swift-coreml-diffusers/blob/main/Diffusion/DiffusionApp.swift
    private static func detectRAM() -> Int {
        let physicalMemory = ProcessInfo.processInfo.physicalMemory
        // Convert bytes to GB (rounded)
        return Int(physicalMemory / (1024 * 1024 * 1024))
    }
    
    /// Reads the M-series generation from a CPU brand string such as "Apple M4 Pro".
    /// Reference: https://github.com/RunanywhereAI/runanywhere-sdks
    static func chipGeneration(fromBrand brand: String) -> Int? {
        guard let match = brand.firstMatch(of: /Apple M(\d+)/) else { return nil }
        return Int(match.1)
    }
    
    /// Reads a string value from sysctl.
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
