import Foundation
import Security
import os.log

final class KeychainService: Sendable {
  
  static let shared = KeychainService()
  
  private let service = "com.opendictation"
  private let logger = Logger.app(category: "Keychain")
  
  private init() {}
  
  @discardableResult
  func save(_ value: String, for key: String) -> Bool {
    delete(key)
    
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
    ]
    
    let status = SecItemAdd(query as CFDictionary, nil)
    
    if status != errSecSuccess {
      logger.error("Failed to save key '\(key)': \(status)")
    }
    
    return status == errSecSuccess
  }
  
  /// - Throws: `KeychainError` when an item may exist but can't be read, e.g. access was denied
  func load(_ key: String) throws -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    
    var result: AnyObject?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw KeychainError(status: status) }
    guard let data = result as? Data,
          let string = String(data: data, encoding: .utf8) else {
      throw KeychainError(status: errSecDecode)
    }
    
    return string
  }
  
  func delete(_ key: String) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key
    ]
    
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecSuccess, status != errSecItemNotFound {
      logger.error("Failed to delete key '\(key)': \(status)")
    }
  }
}

/// A Keychain item that may exist but can't be read.
struct KeychainError: LocalizedError {
  let status: OSStatus

  var errorDescription: String? {
    let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
    return "Couldn't read the API key from the Keychain: \(reason)"
  }
}

extension KeychainService {
  /// Well-known keys for Keychain storage
  enum Key {
    static let apiKey = "openai_api_key"
  }
}
