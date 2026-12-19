import Foundation
import Observation

enum CalendarSource: String, Codable, CaseIterable {
  case apple, google, outlook, notion
}

struct CalendarConnection: Codable, Equatable {
  let id: UUID
  let resourceIDs: [String]
  var datePropertyID: String?
  var notesPropertyID: String?
}

@MainActor @Observable
final class CalendarSources {
  private struct Configuration: Codable {
    var version = 1
    var selectedSource: CalendarSource? = .apple
    var enabled = false
    var pendingDeletion: Set<UUID> = []
    var connections: [String: CalendarConnection] = [:]
    var resourceNames: [String: [String: String]]?

    func validate() throws {
      guard version == 1, !enabled || selectedSource != nil,
        pendingDeletion.isDisjoint(with: connections.values.map(\.id)),
        Set(connections.values.map(\.id)).count == connections.count
      else { throw CocoaError(.fileReadCorruptFile) }
      if let selectedSource, selectedSource != .apple, connections[selectedSource.rawValue] == nil {
        throw CocoaError(.fileReadCorruptFile)
      }
      for (name, connection) in connections {
        let ids = connection.resourceIDs
        guard let source = CalendarSource(rawValue: name), source != .apple,
          !ids.isEmpty,
          ids.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
          Set(ids).count == ids.count
        else { throw CocoaError(.fileReadCorruptFile) }
        if source == .notion {
          guard ids.count == 1, let date = connection.datePropertyID, !date.isEmpty,
            connection.notesPropertyID != date, connection.notesPropertyID != ""
          else { throw CocoaError(.fileReadCorruptFile) }
        } else if connection.datePropertyID != nil || connection.notesPropertyID != nil {
          throw CocoaError(.fileReadCorruptFile)
        }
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

  var selectedSource: CalendarSource? { configuration.selectedSource }
  var enabled: Bool { configuration.enabled }
  var appleEnabled: Bool { selectedSource == .apple && enabled }

  init(
    directory: URL, defaults: UserDefaults = .standard,
    credentials: CalendarCredentials = CalendarCredentials()
  ) {
    self.credentials = credentials
    file = directory.appendingPathComponent("calendar-source.json")
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        let stored = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: file))
        try stored.validate()
        configuration = stored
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
    _ source: CalendarSource, existing: CalendarConnection, resourceIDs: [String], dateID: String?,
    notesID: String?
  ) throws {
    guard connection(for: source) == existing else { throw CalendarCredentialError.superseded }
    var next = configuration
    next.connections[source.rawValue] = CalendarConnection(
      id: existing.id, resourceIDs: resourceIDs, datePropertyID: dateID, notesPropertyID: notesID)
    next.selectedSource = source
    try save(next)
  }

  func select(_ source: CalendarSource) throws {
    var next = configuration
    next.selectedSource = source
    try save(next)
  }

  func connect(
    _ source: CalendarSource, token: CalendarToken, resourceIDs: [String],
    datePropertyID: String? = nil, notesPropertyID: String? = nil
  ) async throws {
    guard staging == nil else { throw AuthorizationFailure.busy }
    guard source == .notion || (token.expiresAt != nil && token.refreshToken?.isEmpty == false)
    else {
      throw CalendarCredentialError.reconnectRequired
    }
    let originalRevision = revision
    let previous = connection(for: source)
    let candidate = CalendarConnection(
      id: UUID(), resourceIDs: resourceIDs, datePropertyID: datePropertyID,
      notesPropertyID: notesPropertyID)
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
      next.selectedSource = source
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
    if next.selectedSource == source {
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
      next.enabled != enabled || next.selectedSource != selectedSource
      || next.selectedSource.flatMap { next.connections[$0.rawValue] }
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
