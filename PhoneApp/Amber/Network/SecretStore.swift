import Foundation
import Security

enum SecretStore {
  private static func query(_ service: String, _ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  static func read(service: String, account: String) -> String? {
    var request = query(service, account)
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  static func write(_ value: String?, service: String, account: String) {
    SecItemDelete(query(service, account) as CFDictionary)
    guard let value, !value.isEmpty else { return }
    var entry = query(service, account)
    entry[kSecValueData as String] = Data(value.utf8)
    entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(entry as CFDictionary, nil)
  }
}
