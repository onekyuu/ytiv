import Foundation

enum CalendarCredentialError: LocalizedError, Equatable {
  case reconnectRequired, superseded

  var errorDescription: String? {
    self == .reconnectRequired ? "日历授权失效，请重新连接。" : "日历连接已变更。"
  }
}

actor CalendarCredentials {
  typealias Refresh = @Sendable (String) async throws -> CalendarToken
  private var refreshing: [UUID: Task<String, Error>] = [:]
  private var calDAVAccounts: [UUID: CalDAVAccount] = [:]
  private let store: any CalendarSecretStore

  init(store: any CalendarSecretStore = CalendarKeychain()) {
    self.store = store
  }

  func save(_ token: CalendarToken, for id: UUID) throws {
    guard !token.requiresAuthorization, token.calDAV != nil || !token.accessToken.isEmpty else {
      throw CalendarCredentialError.reconnectRequired
    }
    try store.write(token, for: id)
    calDAVAccounts[id] = token.calDAV
  }

  func calDAVAccount(for id: UUID) throws -> CalDAVAccount {
    if let account = calDAVAccounts[id] { return account }
    guard let token = try store.read(id), !token.requiresAuthorization, let account = token.calDAV
    else {
      throw CalendarCredentialError.reconnectRequired
    }
    calDAVAccounts[id] = account
    return account
  }

  func invalidateCalDAVAccount(for id: UUID) {
    calDAVAccounts[id] = nil
  }

  func remove(_ id: UUID) throws {
    refreshing[id]?.cancel()
    invalidateCalDAVAccount(for: id)
    try store.delete(id)
  }

  func accessToken(for id: UUID, rejecting rejected: String? = nil, refresh: @escaping Refresh)
    async throws -> String
  {
    try Task.checkCancellation()
    if let task = refreshing[id] { return try await task.value }
    guard let token = try store.read(id), token.calDAV == nil, !token.requiresAuthorization else {
      throw CalendarCredentialError.reconnectRequired
    }
    if token.accessToken != rejected, token.expiresAt.map({ $0 > Date() }) ?? true {
      return token.accessToken
    }
    guard let secret = token.refreshToken, !secret.isEmpty else {
      throw CalendarCredentialError.reconnectRequired
    }

    // The shared task must finish writing the rotated token before any reader can use it.
    let task = Task {
      defer { refreshing[id] = nil }
      var next: CalendarToken
      do {
        next = try await refresh(secret)
      } catch CalendarCredentialError.reconnectRequired {
        try Task.checkCancellation()
        if try store.read(id) == token {
          var invalid = token
          invalid.requiresAuthorization = true
          try store.write(invalid, for: id)
        }
        throw CalendarCredentialError.reconnectRequired
      }
      try Task.checkCancellation()
      guard try store.read(id) == token else { throw CalendarCredentialError.superseded }
      guard let expiry = next.expiresAt, expiry > Date(), !next.accessToken.isEmpty,
        next.refreshToken != "", !next.requiresAuthorization
      else { throw URLError(.cannotParseResponse) }
      if next.refreshToken == nil { next.refreshToken = secret }
      try store.write(next, for: id)
      return next.accessToken
    }
    refreshing[id] = task
    return try await task.value
  }
}
