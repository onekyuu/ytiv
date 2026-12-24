import Foundation
import Observation

enum CalendarSource: String, Codable, CaseIterable {
  case apple, google, caldav
}

struct CalendarConnection: Codable, Equatable {
  let id: UUID
  let resourceIDs: [String]
}

@MainActor @Observable
final class CalendarSources {
  private struct Configuration: Codable {
    var version = 1
    var selectedSource: String? = CalendarSource.apple.rawValue
    var enabled = false
    var pendingDeletion: Set<UUID> = []
    var connections: [String: CalendarConnection] = [:]
    var resourceNames: [String: [String: String]]?

    func validate() throws {
      guard version == 1, !enabled || selectedSource != nil,
        pendingDeletion.isDisjoint(with: connections.values.map(\.id)),
        Set(connections.values.map(\.id)).count == connections.count
      else { throw CocoaError(.fileReadCorruptFile) }
      if let selectedSource, selectedSource != CalendarSource.apple.rawValue,
        connections[selectedSource] == nil
      {
        throw CocoaError(.fileReadCorruptFile)
      }
      for (name, connection) in connections {
        let ids = connection.resourceIDs
        guard name == CalendarSource.google.rawValue || name == CalendarSource.caldav.rawValue,
          !ids.isEmpty,
          ids.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
          Set(ids).count == ids.count
        else { throw CocoaError(.fileReadCorruptFile) }
      }
    }
  }

  private(set) var revision = 0
  @ObservationIgnored var selectionChanged: (() -> Void)?
  private var staging: UUID?
  private let credentials: CalendarCredentials
  private let file: URL
  private var configuration = Configuration()
  private(set) var errorMessage: String?
  private(set) var loadFailed = false
  private(set) var renameNotice: String?

  var selectedSource: CalendarSource? { configuration.selectedSource.flatMap(CalendarSource.init) }
  var enabled: Bool { configuration.enabled }
  var activeSource: CalendarSource? { enabled ? selectedSource : nil }

  init(
    directory: URL, defaults: UserDefaults = .standard,
    credentials: CalendarCredentials = CalendarCredentials()
  ) {
    self.credentials = credentials
    file = directory.appendingPathComponent("calendar-source.json")
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        var stored = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: file))
        var migrated = false
        for name in ["outlook", "notion"] {
          if let old = stored.connections.removeValue(forKey: name) {
            stored.pendingDeletion.insert(old.id)
            migrated = true
          }
          if stored.resourceNames?.removeValue(forKey: name) != nil { migrated = true }
          if stored.selectedSource == name {
            stored.selectedSource = nil
            stored.enabled = false
            migrated = true
          }
        }
        if migrated {
          try save(stored)
        } else {
          try stored.validate()
          configuration = stored
        }
      } else {
        let legacy = defaults.bool(forKey: CalendarAccess.preferenceKey)
        try save(Configuration(enabled: legacy))
      }
    } catch {
      configuration = Configuration(selectedSource: nil)
      loadFailed = true
      errorMessage = "无法载入日历来源设置，自动专注已暂停。请检查 calendar-source.json。"
    }
  }

  func setEnabled(_ enabled: Bool) {
    var next = configuration
    next.enabled = enabled
    do {
      try save(next)
    } catch {
      if !loadFailed { errorMessage = "无法保存日历设置，原设置未变。" }
    }
  }

  func connection(for source: CalendarSource) -> CalendarConnection? {
    configuration.connections[source.rawValue]
  }

  func calDAVAccount() async throws -> CalDAVAccount {
    guard let saved = connection(for: .caldav) else {
      throw CalendarCredentialError.reconnectRequired
    }
    let account = try await credentials.calDAVAccount(for: saved.id)
    try Task.checkCancellation()
    guard saved == connection(for: .caldav) else { throw CalendarCredentialError.superseded }
    return account
  }

  func invalidateCalDAVAccount(for id: UUID) async {
    await credentials.invalidateCalDAVAccount(for: id)
  }

  func accessToken(
    for source: CalendarSource, rejecting rejected: String? = nil,
    refresh: @escaping CalendarCredentials.Refresh
  )
    async throws -> String
  {
    guard let connection = connection(for: source) else {
      throw CalendarCredentialError.reconnectRequired
    }
    let originalRevision = revision
    let value = try await credentials.accessToken(
      for: connection.id, rejecting: rejected, refresh: refresh)
    try Task.checkCancellation()
    guard revision == originalRevision, self.connection(for: source) == connection else {
      throw CalendarCredentialError.superseded
    }
    return value
  }

  func remember(
    _ resources: [CalendarResource], for source: CalendarSource, connection: CalendarConnection
  ) {
    guard selectedSource == source, self.connection(for: source) == connection else { return }
    let old = configuration.resourceNames?[source.rawValue] ?? [:]
    var names = old
    for resource in resources where connection.resourceIDs.contains(resource.id) {
      if let previous = old[resource.id], previous != resource.name {
        renameNotice = "日历「" + previous + "」已改名为「" + resource.name + "」，请检查模式中的日历名称。"
      }
      names[resource.id] = resource.name
    }
    names = names.filter { connection.resourceIDs.contains($0.key) }
    guard names != old else { return }
    var next = configuration
    if next.resourceNames == nil { next.resourceNames = [:] }
    next.resourceNames?[source.rawValue] = names
    do { try save(next) } catch { errorMessage = "无法更新日历名称记录。" }
  }

  func dismissRenameNotice() { renameNotice = nil }

  func update(
    _ source: CalendarSource, existing: CalendarConnection, resourceIDs: [String]
  ) throws {
    guard connection(for: source) == existing else { throw CalendarCredentialError.superseded }
    var next = configuration
    next.connections[source.rawValue] = CalendarConnection(
      id: existing.id, resourceIDs: resourceIDs)
    next.selectedSource = source.rawValue
    try save(next)
  }

  func select(_ source: CalendarSource) throws {
    var next = configuration
    next.selectedSource = source.rawValue
    try save(next)
  }

  func connect(
    _ source: CalendarSource, token: CalendarToken, resourceIDs: [String]
  ) async throws {
    guard staging == nil else { throw AuthorizationFailure.busy }
    let google =
      source == .google && token.calDAV == nil && token.expiresAt != nil
      && token.refreshToken?.isEmpty == false
    let dav =
      source == .caldav && token.calDAV != nil && token.accessToken.isEmpty
      && token.refreshToken == nil
    guard google || dav else {
      throw CalendarCredentialError.reconnectRequired
    }
    let originalRevision = revision
    let previous = connection(for: source)
    let candidate = CalendarConnection(
      id: UUID(), resourceIDs: resourceIDs)
    staging = candidate.id
    defer { staging = nil }
    // Record ownership before writing to Keychain so an interrupted connection is recoverable.
    var staged = configuration
    staged.pendingDeletion.insert(candidate.id)
    try save(staged)
    do {
      try await credentials.save(token, for: candidate.id)
      try Task.checkCancellation()
      guard originalRevision == revision, previous == connection(for: source) else {
        throw CalendarCredentialError.superseded
      }
      var next = configuration
      next.pendingDeletion.remove(candidate.id)
      next.resourceNames?[source.rawValue] = nil
      next.connections[source.rawValue] = candidate
      next.selectedSource = source.rawValue
      if let previous { next.pendingDeletion.insert(previous.id) }
      try save(next)
    } catch {
      try await cleanup(candidate.id)
      throw error
    }
    if let previous {
      do { try await cleanup(previous.id) } catch { errorMessage = "新连接已保存，旧凭据待清理。" }
    }
  }

  var pendingCleanup: Set<UUID> {
    var pending = configuration.pendingDeletion
    if let staging { pending.remove(staging) }
    return pending
  }

  func disconnect(_ source: CalendarSource) async throws {
    var next = configuration
    guard let connection = next.connections.removeValue(forKey: source.rawValue) else { return }
    next.resourceNames?[source.rawValue] = nil
    if next.selectedSource == source.rawValue {
      next.selectedSource = nil
      next.enabled = false
    }
    next.pendingDeletion.insert(connection.id)
    try save(next)
    try await cleanup(connection.id)
  }

  func retryCleanup() async throws {
    for id in pendingCleanup { try await cleanup(id) }
  }

  private func cleanup(_ id: UUID) async throws {
    try await credentials.remove(id)
    var next = configuration
    next.pendingDeletion.remove(id)
    try save(next)
  }

  private func save(_ next: Configuration) throws {
    guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
    try next.validate()
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(next).write(to: file, options: .atomic)
    let changed =
      next.enabled != enabled || next.selectedSource != configuration.selectedSource
      || next.selectedSource.flatMap { next.connections[$0] }
        != selectedSource.flatMap { connection(for: $0) }
    configuration = next
    errorMessage = nil
    if changed {
      renameNotice = nil
      revision += 1
      selectionChanged?()
    }
  }
}
