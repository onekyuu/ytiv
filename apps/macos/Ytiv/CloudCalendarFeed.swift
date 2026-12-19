import FocusCore
import Foundation

@MainActor
final class CloudCalendarFeed {
  struct Selection {
    let source: CalendarSource
    fileprivate let token: CalendarToken
    let resources: [CalendarResource]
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
    try await sources.connect(
      candidate.source, token: candidate.token, resourceIDs: resourceIDs,
      datePropertyID: dateID, notesPropertyID: notesID)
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

  private func savedAPI(_ source: CalendarSource) async throws -> CalendarAPI {
    let provider: CalendarOAuth?
    switch source {
    case .google: provider = try oauth(.google)
    case .outlook: provider = try oauth(.microsoft)
    case .notion: provider = nil
    case .apple: throw CalendarAPIError.missingResource
    }
    let token = try await sources.accessToken(for: source) { refresh in
      guard let provider else { throw CalendarCredentialError.reconnectRequired }
      return try await provider.refresh(refresh)
    }
    return CalendarAPI(http: http, token: token)
  }

  func resourceNames(for source: CalendarSource) async throws -> [String] {
    guard let connection = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    let api = try await savedAPI(source)
    if source == .notion, let id = connection.resourceIDs.first {
      let schema = try await NotionCalendar(api: api).schema(for: id)
      try schema.validate(dateID: connection.datePropertyID, notesID: connection.notesPropertyID)
      return [schema.name]
    }
    let resources = try await directory(source, api: api)
    return try connection.resourceIDs.map { id in
      guard let resource = resources.first(where: { $0.id == id }) else {
        throw CalendarAPIError.missingResource
      }
      return resource.name
    }
  }

  func events(at now: Date) async throws -> [FocusEvent] {
    guard sources.enabled, let source = sources.selectedSource, source != .apple,
      let connection = sources.connection(for: source)
    else { return [] }
    let api = try await savedAPI(source)
    let window = CalendarWindow(start: now)
    func checkSelection() throws {
      try Task.checkCancellation()
      guard sources.enabled, sources.selectedSource == source,
        sources.connection(for: source) == connection
      else { throw CalendarCredentialError.superseded }
    }
    try checkSelection()
    var events: [FocusEvent] = []
    if source == .notion {
      events = try await NotionCalendar(api: api).events(connection: connection, window: window)
    } else {
      let resources = try await directory(source, api: api)
      for id in connection.resourceIDs {
        try checkSelection()
        guard let resource = resources.first(where: { $0.id == id }) else {
          throw CalendarAPIError.missingResource
        }
        if source == .google {
          events += try await GoogleCalendar(api: api).events(
            in: resource, connectionID: connection.id, window: window)
        } else {
          events += try await OutlookCalendar(api: api).events(
            in: resource, connectionID: connection.id, window: window)
        }
      }
    }
    try checkSelection()
    return events
  }
}
