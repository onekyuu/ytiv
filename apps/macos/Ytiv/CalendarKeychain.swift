import Foundation
import Security

struct CalendarToken: Codable, Equatable, Sendable {
  let accessToken: String
  var refreshToken: String?
  var expiresAt: Date?
  var requiresAuthorization = false
  var calDAV: CalDAVAccount?
}

protocol CalendarSecretStore: Sendable {
  func read(_ id: UUID) throws -> CalendarToken?
  func write(_ token: CalendarToken, for id: UUID) throws
  func delete(_ id: UUID) throws
}

struct CalendarKeychain: CalendarSecretStore {
  var service = "local.ytiv.mac.calendar"

  private func query(_ id: UUID) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service, kSecAttrAccount as String: id.uuidString,
    ]
  }

  func read(_ id: UUID) throws -> CalendarToken? {
    var match = query(id)
    match[kSecReturnData as String] = true
    match[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(match as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    try check(status)
    guard let data = result as? Data else { throw CocoaError(.fileReadCorruptFile) }
    return try JSONDecoder().decode(CalendarToken.self, from: data)
  }

  func write(_ token: CalendarToken, for id: UUID) throws {
    let match = query(id)
    let data = try JSONEncoder().encode(token)
    let values = [kSecValueData as String: data]
    let status = SecItemUpdate(match as CFDictionary, values as CFDictionary)
    if status == errSecItemNotFound {
      var item = match
      item[kSecValueData as String] = data
      try check(SecItemAdd(item as CFDictionary, nil))
    } else {
      try check(status)
    }
  }

  func delete(_ id: UUID) throws {
    let status = SecItemDelete(query(id) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  private func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }
}
