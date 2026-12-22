import CryptoKit
import FocusCore
import Foundation

struct CalDAVAccount: Codable, Equatable, Sendable {
  let server: URL
  let username: String
  let password: String

  init(server: String, username: String, password: String) throws {
    guard let endpoint = URL(string: server.trimmingCharacters(in: .whitespacesAndNewlines)),
      endpoint.scheme == "https", endpoint.host?.isEmpty == false,
      endpoint.user == nil, endpoint.password == nil, endpoint.query == nil,
      endpoint.fragment == nil,
      !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty
    else { throw URLError(.badURL) }
    self.server = endpoint
    self.username = username
    self.password = password
  }

  func resolve(_ href: String, relativeTo base: URL) throws -> URL {
    guard !href.isEmpty, let url = URL(string: href, relativeTo: base)?.absoluteURL,
      url.scheme == "https", url.host?.lowercased() == server.host?.lowercased(),
      (url.port ?? 443) == (server.port ?? 443), url.user == nil, url.password == nil,
      url.query == nil, url.fragment == nil
    else { throw CalendarAPIError.invalidResponse }
    return url
  }
}

private final class DAVAuthentication: NSObject, URLSessionTaskDelegate {
  let account: CalDAVAccount
  init(_ account: CalDAVAccount) { self.account = account }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    let space = challenge.protectionSpace
    guard
      [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(
        space.authenticationMethod)
    else { return completionHandler(.performDefaultHandling, nil) }
    guard !space.isProxy(), space.host.lowercased() == account.server.host?.lowercased(),
      space.port == (account.server.port ?? 443), space.protocol == "https",
      challenge.previousFailureCount == 0
    else { return completionHandler(.rejectProtectionSpace, nil) }
    completionHandler(
      .useCredential,
      URLCredential(user: account.username, password: account.password, persistence: .none))
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

private let dav = "DAV:"
private let cal = "urn:ietf:params:xml:ns:caldav"

extension XMLElement {
  fileprivate func child(_ name: String, _ namespace: String = dav) -> XMLElement? {
    elements(forLocalName: name, uri: namespace).first
  }
}

final class CalDAVClient {
  private let account: CalDAVAccount
  private let session: URLSession
  private let offline: Bool
  struct Directory {
    let resources: [CalendarResource]
    fileprivate let urls: [String: URL]
  }

  var directory: Directory?

  init(account: CalDAVAccount, protocolClass: URLProtocol.Type? = nil) {
    self.account = account
    #if DEBUG
      offline =
        protocolClass == nil
        && (NSClassFromString("XCTestCase") != nil
          || ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] != nil)
    #else
      offline = false
    #endif
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 15
    config.timeoutIntervalForResource = 120
    if let protocolClass { config.protocolClasses = [protocolClass] }
    session = URLSession(
      configuration: config, delegate: DAVAuthentication(account), delegateQueue: nil)
  }

  deinit { session.invalidateAndCancel() }

  private struct Row {
    let url: URL
    let properties: [XMLElement]
    func property(_ name: String, _ namespace: String = dav) -> XMLElement? {
      properties.first { $0.localName == name && $0.uri == namespace }
    }
  }

  private func request(_ start: URL, depth: Int, report: String? = nil) async throws -> [Row] {
    guard !offline else { throw URLError(.notConnectedToInternet) }
    var url = try account.resolve(start.absoluteString, relativeTo: account.server)
    for _ in 0..<5 {
      try Task.checkCancellation()
      var request = URLRequest(url: url)
      request.httpMethod = report == nil ? "PROPFIND" : "REPORT"
      request.setValue(String(depth), forHTTPHeaderField: "Depth")
      request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
      let discovery = """
        <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop>
        <d:current-user-principal/><c:calendar-home-set/><d:resourcetype/>
        <d:displayname/><c:supported-calendar-component-set/>
        </d:prop></d:propfind>
        """
      request.httpBody = Data((report ?? discovery).utf8)
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse else { throw CalendarAPIError.invalidResponse }
      if [301, 302, 307, 308].contains(http.statusCode),
        let location = http.value(forHTTPHeaderField: "Location")
      {
        url = try account.resolve(location, relativeTo: url)
        continue
      }
      try CalendarAPIError.checkLimit(http, data: data)
      switch http.statusCode {
      case 401: throw CalendarCredentialError.reconnectRequired
      case 207: return try rows(data, base: url, listing: report == nil && depth == 1)
      default: throw CalendarAPIError.http(http.statusCode)
      }
    }
    throw CalendarAPIError.invalidResponse
  }

  private func rows(_ data: Data, base: URL, listing: Bool) throws -> [Row] {
    guard data.count <= 8 * 1024 * 1024, let xml = String(data: data, encoding: .utf8),
      !xml.contains("<!DOCTYPE"),
      let root = try? XMLDocument(xmlString: xml, options: [.nodeLoadExternalEntitiesNever])
        .rootElement(),
      root.localName == "multistatus", root.uri == dav
    else { throw CalendarAPIError.invalidResponse }
    guard root.child("error") == nil else { throw CalendarAPIError.incomplete }
    return try root.elements(forLocalName: "response", uri: dav).compactMap { row in
      if let status = row.child("status")?.stringValue {
        if listing, let code = status.split(separator: " ").dropFirst().first,
          ["403", "404", "410"].contains(code)
        {
          return nil
        }
        throw CalendarAPIError.incomplete
      }
      guard let href = row.child("href")?.stringValue else { throw CalendarAPIError.incomplete }
      var properties: [XMLElement] = []
      for part in row.elements(forLocalName: "propstat", uri: dav) {
        guard part.child("status")?.stringValue?.split(separator: " ").dropFirst().first == "200",
          let prop = part.child("prop")
        else { continue }
        properties += prop.children?.compactMap { $0 as? XMLElement } ?? []
      }
      guard !properties.isEmpty else { throw CalendarAPIError.incomplete }
      return Row(url: try account.resolve(href, relativeTo: base), properties: properties)
    }
  }

  func events(in resource: CalendarResource, connectionID: UUID, window: CalendarWindow)
    async throws -> [FocusEvent]
  {
    guard let url = directory?.urls[resource.id] else { throw CalendarAPIError.missingResource }
    let format = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)
    let range =
      #"start="\#(window.start.formatted(format))" end="\#(window.end.formatted(format))""#
    let query = """
      <c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
      <d:prop><c:calendar-data><c:expand \(range)/></c:calendar-data></d:prop>
      <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">
      <c:time-range \(range)/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>
      """
    let rows = try await request(url, depth: 1, report: query)
    var events: [FocusEvent] = []
    for row in rows {
      try Task.checkCancellation()
      guard let body = row.property("calendar-data", cal)?.stringValue else {
        throw CalendarAPIError.incomplete
      }
      events += try CalDAVEvents.read(body, calendar: resource.name)
    }
    return window.events(events, connectionID: connectionID, resourceID: resource.id)
  }

  func calendars() async throws -> [CalendarResource] {
    if let directory { return directory.resources }
    var url = account.server
    let root = url.path.isEmpty || url.path == "/"
    if root { url = url.appendingPathComponent(".well-known/caldav") }
    var entries: [Row]
    do { entries = try await request(url, depth: 0) } catch CalendarAPIError.http(let code)
      where root && [404, 405].contains(code)
    {
      entries = try await request(account.server.appendingPathComponent(""), depth: 0)
    }
    guard var row = entries.first else { throw CalendarAPIError.incomplete }
    if row.property("resourcetype")?.child("calendar", cal) == nil {
      if row.property("calendar-home-set", cal) == nil,
        let href = row.property("current-user-principal")?.child("href")?.stringValue
      {
        let principal = try account.resolve(href, relativeTo: row.url)
        guard let user = try await request(principal, depth: 0).first else {
          throw CalendarAPIError.incomplete
        }
        row = user
      }
      let home = row.property("calendar-home-set", cal)?.child("href")?.stringValue
      let directory = try home.map { try account.resolve($0, relativeTo: row.url) } ?? row.url
      entries = try await request(directory, depth: 1)
    }
    var collections: [String: URL] = [:]
    var result: [CalendarResource] = []
    for entry in entries where entry.property("resourcetype")?.child("calendar", cal) != nil {
      if let components = entry.property("supported-calendar-component-set", cal),
        !components.elements(forLocalName: "comp", uri: cal).contains(where: {
          $0.attribute(forName: "name")?.stringValue == "VEVENT"
        })
      {
        continue
      }
      let id = SHA256.hash(data: Data(entry.url.absoluteString.utf8)).map {
        String(format: "%02x", $0)
      }.joined()
      guard collections[id] == nil else { continue }
      collections[id] = entry.url
      let name = entry.property("displayname")?.stringValue ?? ""
      result.append(
        CalendarResource(id: id, name: name.isEmpty ? entry.url.lastPathComponent : name))
    }
    directory = Directory(resources: result, urls: collections)
    return result
  }
}
