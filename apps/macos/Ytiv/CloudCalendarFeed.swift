import FocusCore
import Foundation

private protocol CloudCalendar {
  func calendars() async throws -> [CalendarResource]
  func events(in resource: CalendarResource, connectionID: UUID, window: CalendarWindow)
    async throws -> [FocusEvent]
}

extension CalendarAPI: CloudCalendar {
  func calendars() async throws -> [CalendarResource] {
    try await GoogleCalendar(api: self).calendars()
  }

  func events(in resource: CalendarResource, connectionID: UUID, window: CalendarWindow)
    async throws -> [FocusEvent]
  {
    let scoped = CalendarAPI(http: http, token: token)
    return try await GoogleCalendar(api: scoped).events(
      in: resource, connectionID: connectionID, window: window)
  }
}
extension CalDAVClient: CloudCalendar {}

@MainActor
final class CloudCalendarFeed {
  struct Selection {
    let source: CalendarSource
    fileprivate let token: CalendarToken?
    let resources: [CalendarResource]
    fileprivate var existing: CalendarConnection?
  }

  private let sources: CalendarSources
  private let http: any CalendarTransport
  private let client: CalendarOAuth.Client?
  private let davProtocol: URLProtocol.Type?
  private static let directoryLifetime: TimeInterval = 5 * 60
  private var davCache: (revision: Int, fetched: Date, directory: CalDAVClient.Directory)?

  func clearDirectory() { davCache = nil }

  init(
    sources: CalendarSources, http: any CalendarTransport = CalendarHTTP(),
    client: CalendarOAuth.Client? = CalendarOAuth.configuredClient,
    davProtocol: URLProtocol.Type? = nil
  ) {
    self.sources = sources
    self.http = http
    self.client = client
    self.davProtocol = davProtocol
  }

  func prepareCalDAV(_ account: CalDAVAccount) async throws -> Selection {
    let provider = CalDAVClient(account: account, protocolClass: davProtocol)
    let resources = try await provider.calendars()
    try Task.checkCancellation()
    return Selection(
      source: .caldav, token: CalendarToken(accessToken: "", calDAV: account), resources: resources)
  }

  private let session = CalendarAuthorization()
  private var limitedUntil: [UUID: ContinuousClock.Instant] = [:]
  private(set) var resourceWarning: String?

  private func oauth() throws -> CalendarOAuth {
    guard let client else { throw AuthorizationFailure.unavailable }
    return CalendarOAuth(client: client, http: http)
  }

  func authorize(browser: AuthorizationBrowser) async throws
    -> Selection
  {
    let token = try await oauth().authorize(using: session, browser: browser)
    let api = CalendarAPI(http: http, token: token.accessToken)
    let resources = try await GoogleCalendar(api: api).calendars()
    return Selection(source: .google, token: token, resources: resources)
  }

  func edit(_ source: CalendarSource) async throws -> Selection {
    guard let saved = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    return try await readSaved(source) { provider in
      let choices = try await provider.calendars()
      return Selection(source: source, token: nil, resources: choices, existing: saved)
    }
  }

  func confirm(_ candidate: Selection, resourceIDs: [String]) async throws {
    guard !resourceIDs.isEmpty, Set(resourceIDs).isSubset(of: candidate.resources.map(\.id)) else {
      throw CalendarAPIError.missingResource
    }
    try Task.checkCancellation()
    if let existing = candidate.existing {
      try sources.update(candidate.source, existing: existing, resourceIDs: resourceIDs)
    } else if let token = candidate.token {
      try await sources.connect(candidate.source, token: token, resourceIDs: resourceIDs)
    } else {
      throw CalendarCredentialError.superseded
    }
    if let confirmed = sources.connection(for: candidate.source) {
      sources.remember(candidate.resources, for: candidate.source, connection: confirmed)
    }
  }

  private func savedAPI(_ source: CalendarSource, rejecting tokenToReplace: String? = nil)
    async throws -> CalendarAPI
  {
    guard source == .google else { throw CalendarAPIError.missingResource }
    let provider = try oauth()
    let token = try await sources.accessToken(for: source, rejecting: tokenToReplace) { refresh in
      return try await provider.refresh(refresh)
    }
    return CalendarAPI(http: http, token: token)
  }

  // A catalog lookup or a quick switch back must respect the same server wait as polling.
  private func readSaved<T>(
    _ source: CalendarSource, operation: @MainActor (any CloudCalendar) async throws -> T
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
    } catch CalendarCredentialError.reconnectRequired where source == .caldav {
      await sources.invalidateCalDAVAccount(for: connection.id)
      throw CalendarCredentialError.reconnectRequired
    } catch CalendarAPIError.limited(let delay) {
      limitedUntil[connection.id] = ContinuousClock.now.advanced(
        by: .seconds(delay ?? CloudRefreshPolicy.firstRetry))
      throw CalendarAPIError.limited(delay)
    }
  }

  private func authenticatedRead<T>(
    _ source: CalendarSource, operation: @MainActor (any CloudCalendar) async throws -> T
  ) async throws -> T {
    let revision = sources.revision
    let value: T
    if source == .caldav {
      let account = try await sources.calDAVAccount()
      guard revision == sources.revision else { throw CalendarCredentialError.superseded }
      value = try await operation(CalDAVClient(account: account, protocolClass: davProtocol))
    } else {
      let api = try await savedAPI(source)
      do {
        value = try await operation(api)
      } catch CalendarCredentialError.reconnectRequired {
        try Task.checkCancellation()
        guard revision == sources.revision else { throw CalendarCredentialError.superseded }
        let fresh = try await savedAPI(source, rejecting: api.token)
        value = try await operation(fresh)
      }
    }
    try Task.checkCancellation()
    guard revision == sources.revision else { throw CalendarCredentialError.superseded }
    return value
  }

  private func selectedResources(for source: CalendarSource) async throws -> [CalendarResource] {
    guard let connection = sources.connection(for: source) else {
      throw CalendarAPIError.missingResource
    }
    return try await readSaved(source) { provider in
      let all = try await provider.calendars()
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
    guard let source = sources.activeSource, source != .apple,
      let connection = sources.connection(for: source)
    else { return [] }
    let revision = sources.revision
    let window = CalendarWindow(start: now)
    let cached = davCache.flatMap { entry in
      let age = now.timeIntervalSince(entry.fetched)
      return entry.revision == revision && (0..<Self.directoryLifetime).contains(age) ? entry : nil
    }
    // Restore the directory only after a complete read, keeping its original discovery time.
    davCache = nil
    var discovered: CalDAVClient.Directory?
    let result: (resources: [CalendarResource], events: [FocusEvent]) = try await readSaved(source)
    { provider in
      let dav = provider as? CalDAVClient
      dav?.directory = cached?.directory
      let resources = try await provider.calendars()
      discovered = dav?.directory
      var readable: [CalendarResource] = []
      var events: [FocusEvent] = []
      for resource in resources where connection.resourceIDs.contains(resource.id) {
        try Task.checkCancellation()
        guard revision == sources.revision else { throw CalendarCredentialError.superseded }
        do {
          events += try await provider.events(
            in: resource, connectionID: connection.id, window: window)
          readable.append(resource)
        } catch CalendarAPIError.missingResource { continue } catch CalendarAPIError.http(let code)
          where [403, 404, 410].contains(code)
        {
          continue
        }
      }
      guard !readable.isEmpty else { throw CalendarAPIError.missingResource }
      return (readable, events)
    }
    if let discovered, result.resources.count == connection.resourceIDs.count {
      davCache = (revision, cached?.fetched ?? now, discovered)
    }
    sources.remember(result.resources, for: source, connection: connection)
    resourceWarning =
      result.resources.count < connection.resourceIDs.count ? "部分日历已移除或失去访问权限，请检查日历选择。" : nil
    return result.events
  }
}
