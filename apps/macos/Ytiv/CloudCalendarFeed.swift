import FocusCore
import Foundation

@MainActor
final class CloudCalendarFeed {
  struct Selection {
    let source: CalendarSource
    fileprivate let token: CalendarToken
    let resources: [CalendarResource]
    fileprivate var existing: CalendarConnection?
  }

  private let sources: CalendarSources
  private let http: any CalendarTransport
  private let clientID: (DesktopCalendarClient) -> String?

  init(
    sources: CalendarSources, http: any CalendarTransport = CalendarHTTP(),
    clientID: @escaping (DesktopCalendarClient) -> String? = { $0.clientID }
  ) {
    self.sources = sources
    self.http = http
    self.clientID = clientID
  }

  private let session = CalendarAuthorization()
  private var limitedUntil: [UUID: ContinuousClock.Instant] = [:]
  private(set) var resourceWarning: String?

  private func oauth(_ client: DesktopCalendarClient) throws -> CalendarOAuth {
    guard let value = clientID(client) else { throw AuthorizationFailure.unavailable }
    return CalendarOAuth(client: client, clientID: value, http: http)
  }

  func authorize(_ client: DesktopCalendarClient, browser: AuthorizationBrowser) async throws
    -> Selection
  {
    let token = try await oauth(client).authorize(using: session, browser: browser)
    let source: CalendarSource = client == .google ? .google : .outlook
    let resources = try await directory(
      source, api: CalendarAPI(http: http, token: token.accessToken))
    return Selection(source: source, token: token, resources: resources)
  }

  func discoverNotion(token: String, databaseID: String) async throws -> Selection {
    let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
    let database = databaseID.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !secret.isEmpty, !secret.contains(where: \.isNewline), !database.isEmpty else {
      throw CalendarAPIError.invalidResponse
    }
    let notion = NotionCalendar(api: .init(http: http, token: secret))
    let resources = try await notion.dataSources(databaseID: database)
    return Selection(
      source: .notion, token: CalendarToken(accessToken: secret), resources: resources)
  }

  func properties(for id: String, in candidate: Selection) async throws -> NotionCalendar.Schema {
    guard candidate.source == .notion, candidate.resources.contains(where: { $0.id == id }) else {
      throw CalendarAPIError.missingResource
    }
    return try await NotionCalendar(api: .init(http: http, token: candidate.token.accessToken))
      .schema(for: id)
  }

  func edit(_ source: CalendarSource) async throws -> Selection {
    guard let saved = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    return try await readSaved(source) { api in
      let choices: [CalendarResource]
      if source == .notion, let id = saved.resourceIDs.first {
        let schema = try await NotionCalendar(api: api).schema(for: id)
        choices = [CalendarResource(id: id, name: schema.name)]
      } else {
        choices = try await directory(source, api: api)
      }
      return Selection(
        source: source, token: CalendarToken(accessToken: api.token), resources: choices,
        existing: saved)
    }
  }

  func confirm(
    _ candidate: Selection, resourceIDs: [String], dateID: String? = nil, notesID: String? = nil
  ) async throws {
    guard !resourceIDs.isEmpty, Set(resourceIDs).isSubset(of: candidate.resources.map(\.id)) else {
      throw CalendarAPIError.missingResource
    }
    if candidate.source == .notion {
      guard resourceIDs.count == 1 else { throw CalendarAPIError.selectProperties }
      let schema = try await properties(for: resourceIDs[0], in: candidate)
      try schema.validate(dateID: dateID, notesID: notesID)
    }
    try Task.checkCancellation()
    if let existing = candidate.existing {
      try sources.update(
        candidate.source, existing: existing, resourceIDs: resourceIDs, dateID: dateID,
        notesID: notesID)
    } else {
      try await sources.connect(
        candidate.source, token: candidate.token, resourceIDs: resourceIDs,
        datePropertyID: dateID, notesPropertyID: notesID)
    }
    if let confirmed = sources.connection(for: candidate.source) {
      sources.remember(candidate.resources, for: candidate.source, connection: confirmed)
    }
  }

  private func directory(_ source: CalendarSource, api: CalendarAPI) async throws
    -> [CalendarResource]
  {
    switch source {
    case .google: return try await GoogleCalendar(api: api).calendars()
    case .outlook: return try await OutlookCalendar(api: api).calendars()
    default: throw CalendarAPIError.missingResource
    }
  }

  private func savedAPI(_ source: CalendarSource, rejecting tokenToReplace: String? = nil)
    async throws -> CalendarAPI
  {
    let provider: CalendarOAuth?
    switch source {
    case .google: provider = try oauth(.google)
    case .outlook: provider = try oauth(.microsoft)
    case .notion: provider = nil
    case .apple: throw CalendarAPIError.missingResource
    }
    let token = try await sources.accessToken(for: source, rejecting: tokenToReplace) { refresh in
      guard let provider else { throw CalendarCredentialError.reconnectRequired }
      return try await provider.refresh(refresh)
    }
    return CalendarAPI(http: http, token: token)
  }

  // A catalog lookup or a quick switch back must respect the same server wait as polling.
  private func readSaved<T>(
    _ source: CalendarSource, operation: @MainActor (CalendarAPI) async throws -> T
  ) async throws -> T {
    guard let connection = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    let now = ContinuousClock.now
    limitedUntil = limitedUntil.filter { $0.value > now }
    if let deadline = limitedUntil[connection.id] {
      let wait = now.duration(to: deadline).components
      throw CalendarAPIError.limited(Double(wait.seconds) + Double(wait.attoseconds) / 1e18)
    }
    do {
      return try await authenticatedRead(source, operation: operation)
    } catch CalendarAPIError.limited(let delay) {
      limitedUntil[connection.id] = ContinuousClock.now.advanced(
        by: .seconds(delay ?? CloudRefreshPolicy.firstRetry))
      throw CalendarAPIError.limited(delay)
    }
  }

  private func authenticatedRead<T>(
    _ source: CalendarSource, operation: @MainActor (CalendarAPI) async throws -> T
  ) async throws -> T {
    let revision = sources.revision
    let api = try await savedAPI(source)
    let value: T
    do {
      value = try await operation(api)
    } catch CalendarCredentialError.reconnectRequired where source != .notion {
      try Task.checkCancellation()
      guard revision == sources.revision else { throw CalendarCredentialError.superseded }
      let fresh = try await savedAPI(source, rejecting: api.token)
      value = try await operation(fresh)
    }
    try Task.checkCancellation()
    guard revision == sources.revision else { throw CalendarCredentialError.superseded }
    return value
  }

  private func selectedResources(for source: CalendarSource) async throws -> [CalendarResource] {
    guard let connection = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    return try await readSaved(source) { api in
      if source == .notion, let id = connection.resourceIDs.first {
        let schema = try await NotionCalendar(api: api).schema(for: id)
        try schema.validate(dateID: connection.datePropertyID, notesID: connection.notesPropertyID)
        return [CalendarResource(id: id, name: schema.name)]
      }
      let all = try await directory(source, api: api)
      let selected = all.filter { connection.resourceIDs.contains($0.id) }
      guard !selected.isEmpty else { throw CalendarAPIError.missingResource }
      return selected
    }
  }

  func resourceNames(for source: CalendarSource) async throws -> [String] {
    let resources = try await selectedResources(for: source)
    if let selected = sources.connection(for: source) {
      sources.remember(resources, for: source, connection: selected)
    }
    return resources.map(\.name)
  }

  func activate(_ source: CalendarSource) async throws {
    let resources = try await selectedResources(for: source)
    try Task.checkCancellation()
    guard let selected = sources.connection(for: source),
      selected.resourceIDs.count == resources.count
    else {
      throw CalendarAPIError.missingResource
    }
    try sources.select(source)
    sources.remember(resources, for: source, connection: selected)
  }

  func events(at now: Date) async throws -> [FocusEvent] {
    guard sources.enabled, let source = sources.selectedSource, source != .apple,
      let connection = sources.connection(for: source)
    else { return [] }
    let revision = sources.revision
    let window = CalendarWindow(start: now)
    let result: (resources: [CalendarResource], events: [FocusEvent]) = try await readSaved(source)
    { api in
      if source == .notion {
        let page = try await NotionCalendar(api: api).snapshot(
          connection: connection, window: window)
        return ([page.resource], page.events)
      }
      let resources = try await directory(source, api: api)
      var readable: [CalendarResource] = []
      var events: [FocusEvent] = []
      for resource in resources where connection.resourceIDs.contains(resource.id) {
        try Task.checkCancellation()
        guard revision == sources.revision else { throw CalendarCredentialError.superseded }
        let scoped = CalendarAPI(http: http, token: api.token)
        do {
          if source == .google {
            events += try await GoogleCalendar(api: scoped).events(
              in: resource, connectionID: connection.id, window: window)
          } else {
            events += try await OutlookCalendar(api: scoped).events(
              in: resource, connectionID: connection.id, window: window)
          }
          readable.append(resource)
        } catch CalendarAPIError.missingResource { continue } catch CalendarAPIError.http(403) {
          continue
        }
      }
      guard !readable.isEmpty else { throw CalendarAPIError.missingResource }
      return (readable, events)
    }
    sources.remember(result.resources, for: source, connection: connection)
    resourceWarning =
      result.resources.count < connection.resourceIDs.count ? "部分日历已移除或失去访问权限，请检查日历选择。" : nil
    return result.events
  }
}
