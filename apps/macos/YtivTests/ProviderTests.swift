import CryptoKit
import FocusCore
import XCTest

@testable import Ytiv

private actor CalendarScript: CalendarTransport {
  private var replies: [(Int, String)]
  private(set) var requests: [URLRequest] = []

  init(_ replies: String...) { self.replies = replies.map { (200, $0) } }
  init(status: Int, body: String = "{}") { replies = [(status, body)] }

  func send(_ request: URLRequest, to endpoint: CalendarHTTP.Endpoint) throws -> (
    Data, HTTPURLResponse
  ) {
    let url = try XCTUnwrap(request.url)
    XCTAssertEqual(url.host, endpoint.rawValue)
    XCTAssertEqual(url.scheme, "https")
    requests.append(request)
    guard !replies.isEmpty else { throw URLError(.badServerResponse) }
    let (status, json) = replies.removeFirst()
    return (
      Data(json.utf8),
      try XCTUnwrap(
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    )
  }
}

private func fields(_ url: URL) -> [String: String] {
  var result: [String: String] = [:]
  for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
    result[item.name] = item.value
  }
  return result
}

@MainActor
private final class ConsentBrowser: AuthorizationBrowser {
  var opened: URL?
  var redirect: URL?
  var callback: ((Result<URL, Error>) -> Void)?
  func start(
    host: String, ready: @escaping (URL) -> Void, callback: @escaping (Result<URL, Error>) -> Void
  ) throws {
    let local = try XCTUnwrap(URL(string: "http://\(host):38210/"))
    redirect = local
    self.callback = callback
    ready(local)
  }
  func open(_ url: URL) -> Bool {
    opened = url
    guard let redirect, let state = fields(url)["state"] else { return false }
    callback?(
      .success(
        redirect.appending(queryItems: [
          .init(name: "state", value: state), .init(name: "code", value: "a+b&c="),
        ])))
    return true
  }
  func stop() { callback = nil }
}

final class ProviderTests: XCTestCase {
  func testHiddenMarkupCannotTriggerTags() {
    let html =
      #"<html><head><style>.test{color:red}</style></head><body><div style="display: none">#hidden</div><p>学习</p><span hidden>#hidden</span><span style="visibility:hidden">#private</span><p>#jp</p></body></html>"#
    let text = CalendarEventValues.visibleText(html)
    XCTAssertEqual(text.split(whereSeparator: \.isWhitespace), ["学习", "#jp"])
  }

  func testRepeatedCursorOrPartialGoogleResponseNeverPublishes() async throws {
    let loop = #"{"items":[],"nextPageToken":"same"}"#
    let http = CalendarScript(loop, loop, #"{"nextPageToken":"empty"}"#)
    let google = GoogleCalendar(api: .init(http: http, token: "T"))
    for expected in [CalendarAPIError.incomplete, .invalidResponse] {
      do {
        _ = try await google.calendars()
        XCTFail("Unexpected partial directory")
      } catch { XCTAssertEqual(error as? CalendarAPIError, expected) }
    }
  }

  func testNotionMissingDatePropertyDoesNotClearSnapshot() async throws {
    let omitted =
      #"{"results":[{"object":"page","id":"one","in_trash":false,"properties":{}}],"has_more":false}"#
    let notion = NotionCalendar(api: .init(http: CalendarScript(notionSchema, omitted), token: "T"))
    do {
      _ = try await notion.events(connection: notionConnection, window: window)
      XCTFail("Missing date was treated as an empty list")
    } catch { XCTAssertEqual(error as? CalendarAPIError, .selectProperties) }
  }

  func testOAuthRefreshRejectsInvalidGrantAndKeepsTransientFailureDistinct() async throws {
    let rejected = CalendarOAuth(
      client: .google, clientID: "id",
      http: CalendarScript(status: 400, body: #"{"error":"invalid_grant"}"#))
    do {
      _ = try await rejected.refresh("R")
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    let retry = CalendarOAuth(client: .microsoft, clientID: "id", http: CalendarScript(status: 503))
    do {
      _ = try await retry.refresh("R")
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarAPIError, .http(503)) }
  }
  @MainActor
  func testRuntimeReadsSelectedCloudWithoutApplePermission() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let token = CalendarToken(
      accessToken: "google", refreshToken: "refresh", expiresAt: .distantFuture)
    try await sources.connect(.google, token: token, resourceIDs: ["work"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    sources.setEnabled(true)
    let directory = #"{"items":[{"id":"work","summary":"学习"},{"id":"ignore","summary":"其他"}]}"#
    let http = CalendarScript(directory, directory, try sample("google"))
    let cloud = CloudCalendarFeed(sources: sources, http: http, clientID: { _ in "test" })
    let input = CalendarInput(sources: sources, cloud: cloud)
    let names = try await input.names()
    XCTAssertEqual(names, ["学习"])
    var profile = FocusProfile(name: "面试")
    profile.tags = ["#jp"]
    let monitor = FocusMonitor(
      profiles: { [profile] }, now: { self.window.start },
      access: { input.access }, read: input.events)
    sources.selectionChanged = { [weak monitor] in monitor?.sourceChanged() }
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.name, "面试")
    sources.setEnabled(false)
    try sources.select(.apple)
    XCTAssertNil(monitor.current)
    XCTAssertEqual(try store.read(saved.id), token)
  }
  @MainActor
  func testConnectionThroughSelectionAndReadingUsesOnlySavedSource() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    sources.setEnabled(false)
    let grant = #"{"access_token":"google","refresh_token":"r","expires_in":3600}"#
    let directory = #"{"items":[{"id":"ignored","summary":"学习"},{"id":"keep","summary":"学习"}]}"#
    let outlookDirectory = #"{"value":[{"id":"out","name":"学习"}]}"#
    let database = #"{"data_sources":[{"id":"tasks","name":"学习"}]}"#
    let http = CalendarScript(
      grant, directory, directory, try sample("google"),
      grant.replacingOccurrences(of: "google", with: "outlook"), outlookDirectory, outlookDirectory,
      try sample("outlook"),
      database, notionSchema, notionSchema, try sample("notion"), directory, try sample("google"))
    let feed = CloudCalendarFeed(sources: sources, http: http, clientID: { _ in "test" })
    defer {
      for source in CalendarSource.allCases {
        if let connection = sources.connection(for: source) { try? store.delete(connection.id) }
      }
    }
    let google = try await feed.authorize(.google, browser: ConsentBrowser())
    XCTAssertEqual(sources.selectedSource, .apple)
    try await feed.confirm(google, resourceIDs: ["keep"])
    XCTAssertFalse(sources.enabled)
    sources.setEnabled(true)
    let first = try await feed.events(at: window.start)
    let outlook = try await feed.authorize(.microsoft, browser: ConsentBrowser())
    try await feed.confirm(outlook, resourceIDs: ["out"])
    let second = try await feed.events(at: window.start)
    let notion = try await feed.discoverNotion(token: "notion", databaseID: "db")
    try await feed.confirm(notion, resourceIDs: ["tasks"], dateID: "when", notesID: "memo")
    let third = try await feed.events(at: window.start)
    try sources.select(.google)
    let again = try await feed.events(at: window.start)
    XCTAssertEqual(first.first?.id, again.first?.id)
    let expected = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(try sample("expected").utf8)) as? [String: Any])
    for events in [first, second, third, again] {
      XCTAssertEqual(events.count, 1)
      let event = try XCTUnwrap(events.first)
      XCTAssertEqual(event.calendarName, expected["calendarName"] as? String)
      XCTAssertEqual(event.title, expected["title"] as? String)
      XCTAssertEqual(event.notes, expected["notes"] as? String)
      XCTAssertEqual(event.start.ISO8601Format(), expected["start"] as? String)
      XCTAssertEqual(event.end.ISO8601Format(), expected["end"] as? String)
    }
    let calls = await http.requests
    XCTAssertFalse(calls.contains { $0.url?.path.contains("ignored") == true })
    XCTAssertEqual(calls.last?.value(forHTTPHeaderField: "Authorization"), "Bearer google")
  }
  func testNotionRejectsTruncatedOrLoopingPages() async throws {
    let incomplete =
      #"{"results":[],"has_more":false,"request_status":{"type":"incomplete","incomplete_reason":"query_result_limit_reached"}}"#
    let more = #"{"results":[],"has_more":true,"next_cursor":"cursor"}"#
    let http = CalendarScript(notionSchema, more, incomplete, notionSchema, more, more)
    let notion = NotionCalendar(api: .init(http: http, token: "T"))
    for _ in 0..<2 {
      do {
        _ = try await notion.events(connection: notionConnection, window: window)
        XCTFail("Partial data accepted")
      } catch { XCTAssertEqual(error as? CalendarAPIError, .incomplete) }
    }
  }
  func testNotionRenameKeepsMappingAndMissingColumnsRequireSelection() async throws {
    let renamed = notionSchema.replacingOccurrences(of: "时间", with: "开始结束")
    let missing = renamed.replacingOccurrences(of: "when", with: "replacement")
    let changed = renamed.replacingOccurrences(of: "rich_text", with: "number")
    let http = CalendarScript(
      renamed, try sample("notion").replacingOccurrences(of: "时间", with: "开始结束"), missing, changed)
    let notion = NotionCalendar(api: .init(http: http, token: "T"))
    let events = try await notion.events(connection: notionConnection, window: window)
    XCTAssertEqual(events.first?.notes, "#jp")
    for _ in 0..<2 {
      do {
        _ = try await notion.events(connection: notionConnection, window: window)
        XCTFail("Mapping silently changed")
      } catch { XCTAssertEqual(error as? CalendarAPIError, .selectProperties) }
    }
    let requests = await http.requests
    XCTAssertEqual(requests.filter { $0.httpMethod == "POST" }.count, 1)
  }
  func testNotionUsesOnlySelectedRichTextAndTitle() async throws {
    let http = CalendarScript(
      notionSchema, try sample("notion"), notionSchema, try sample("notion"))
    let notion = NotionCalendar(api: .init(http: http, token: "T"))
    let events = try await notion.events(connection: notionConnection, window: window)
    let item = try XCTUnwrap(events.first)
    XCTAssertEqual(item.title, "口语")
    XCTAssertEqual(item.notes, "#jp")
    var noNotes = notionConnection
    noNotes.notesPropertyID = nil
    let without = try await notion.events(connection: noNotes, window: window)
    XCTAssertEqual(without.first?.notes, "")
    let sent = await http.requests
    XCTAssertFalse(try XCTUnwrap(sent.last?.url).absoluteString.contains("memo"))
  }

  func testLocalClockRejectsSpringGapAndAutumnAmbiguity() {
    XCTAssertNil(
      CalendarEventValues.localTimestamp("2026-03-08T02:30:00", zone: "America/New_York"))
    XCTAssertNil(
      CalendarEventValues.localTimestamp("2026-11-01T01:30:00", zone: "America/New_York"))
    XCTAssertNil(CalendarEventValues.localTimestamp("2026-12-20T09:00:00", zone: "Invalid/Zone"))
    XCTAssertEqual(
      CalendarEventValues.localTimestamp("2026-12-20T09:00:00", zone: "Asia/Tokyo"),
      window.start.addingTimeInterval(-1800))
  }
  func testNotionSkipsInvalidDatesAndTrashedPages() async throws {
    let inputs = [
      #"{"start":"2026-12-20T09:00:00+09:00","end":"2026-12-20T10:00:00+09:00"}"#,
      #"{"start":"2026-12-20","end":"2026-12-21"}"#,
      #"{"start":"2026-12-20T00:00:00Z","end":null}"#, "null",
      #"{"start":"2026-12-20T00:00:00","end":"2026-12-20T01:00:00"}"#,
      #"{"start":"2026-12-20T00:00:00Z","end":"2026-12-20T01:00:00Z"}"#,
    ]
    let rows = inputs.enumerated().map { index, date in
      #"{"id":"p\#(index)","object":"page","in_trash":\#(index == 5),"properties":{"Date":{"type":"date","id":"when","date":\#(date)}}}"#
    }
    let notion = NotionCalendar(
      api: .init(
        http: CalendarScript(
          notionSchema, "{\"results\":[\(rows.joined(separator: ","))],\"has_more\":false}"),
        token: "T"))
    let events = try await notion.events(connection: notionConnection, window: window)
    XCTAssertEqual(events.count, 1)
    XCTAssertEqual(events.first?.start, window.start.addingTimeInterval(-1800))
    XCTAssertEqual(events.first?.end, window.start.addingTimeInterval(1800))
  }
  private var notionConnection: CalendarConnection {
    CalendarConnection(
      id: id, resourceIDs: ["tasks"], datePropertyID: "when", notesPropertyID: "memo")
  }

  func testNotionQueryPaginatesAndKeepsOngoingRanges() async throws {
    let page = try sample("notion").replacingOccurrences(
      of: "2026-12-20T09:00:00", with: "2026-12-19T09:00:00")
    let http = CalendarScript(
      notionSchema, #"{"results":[],"has_more":true,"next_cursor":"next"}"#, page)
    let notion = NotionCalendar(api: .init(http: http, token: "T"))
    let events = try await notion.events(connection: notionConnection, window: window)
    XCTAssertEqual(events.map(\.title), ["口语"])
    XCTAssertEqual(events.first?.start, window.start.addingTimeInterval(-88200))
    let requests = await http.requests
    XCTAssertEqual(requests.count, 3)
    for request in requests.dropFirst() {
      let url = try XCTUnwrap(request.url)
      XCTAssertEqual(url.path, "/v1/data_sources/tasks/query")
      XCTAssertEqual(request.httpMethod, "POST")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Notion-Version"), "2026-12-01")
      let props = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.filter {
        $0.name == "filter_properties"
      }.compactMap(\.value)
      XCTAssertEqual(props, ["title", "when", "memo"])
      let json = try XCTUnwrap(
        JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
      XCTAssertEqual(json["result_type"] as? String, "page")
      let filter = try XCTUnwrap(json["filter"] as? [String: Any])
      XCTAssertEqual(filter["property"] as? String, "when")
      XCTAssertEqual(filter["date"] as? [String: Bool], ["is_not_empty": true])
    }
    let last = try XCTUnwrap(requests.last?.httpBody)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
    XCTAssertEqual(json["start_cursor"] as? String, "next")
  }
  func testNotionPermissionFailuresAreActionable() async throws {
    for (code, expected) in [(403, CalendarAPIError.readPermission), (404, .missingResource)] {
      let notion = NotionCalendar(api: .init(http: CalendarScript(status: code), token: "T"))
      do {
        _ = try await notion.dataSources(databaseID: "db")
        XCTFail()
      } catch { XCTAssertEqual(error as? CalendarAPIError, expected) }
    }
    let unauthorized = NotionCalendar(api: .init(http: CalendarScript(status: 401), token: "T"))
    do {
      _ = try await unauthorized.dataSources(databaseID: "db")
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
  }
  private let notionSchema =
    #"{"id":"tasks","name":"学习","title":[{"plain_text":"学习"}],"properties":{"标题":{"type":"title","id":"title"},"时间":{"type":"date","id":"when"},"计划":{"type":"date","id":"plan"},"笔记":{"type":"rich_text","id":"memo"},"数量":{"type":"number","id":"count"}}}"#

  func testNotionDiscoversDataSourcesAndTypedProperties() async throws {
    let http = CalendarScript(
      #"{"data_sources":[{"id":"tasks","name":"学习"},{"id":"other","name":"工作"}]}"#, notionSchema)
    let notion = NotionCalendar(api: .init(http: http, token: "notion"))
    let sources = try await notion.dataSources(databaseID: "database")
    XCTAssertEqual(sources.map(\.id), ["tasks", "other"])
    let schema = try await notion.schema(for: "tasks")
    XCTAssertEqual(Set(schema.dates.map(\.id)), ["when", "plan"])
    XCTAssertEqual(schema.notes.map(\.name), ["笔记"])
    let requests = await http.requests
    XCTAssertEqual(
      requests.map { $0.url?.path }, ["/v1/databases/database", "/v1/data_sources/tasks"])
    for request in requests {
      XCTAssertEqual(request.value(forHTTPHeaderField: "Notion-Version"), "2026-12-01")
      XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer notion")
    }
  }
  func testOutlookFullBodyAndRedactedContent() async throws {
    let html = try sample("outlook").replacingOccurrences(
      of: "\"contentType\": \"text\"", with: "\"contentType\": \"html\""
    ).replacingOccurrences(of: "#jp", with: "<p>口语</p><b>#JP</b>")
    let hidden = try sample("outlook").replacingOccurrences(
      of: "\"body\":", with: "\"bodyPreview\":\"#wrong\",\"hidden\":")
    let graph = OutlookCalendar(
      api: .init(http: CalendarScript(html, hidden, try sample("outlook")), token: "T"))
    for expected in ["口语 #JP", "", "#jp"] {
      let events = try await graph.events(
        in: .init(id: "a", name: "学习"), connectionID: id, window: window)
      let selected = try XCTUnwrap(events.first)
      XCTAssertEqual(selected.calendarName, "学习")
      XCTAssertEqual(
        selected.notes.split(whereSeparator: \.isWhitespace).joined(separator: " "), expected)
    }
  }
  func testOutlookExceptionIdentityAndFiltering() async throws {
    let time =
      #""start":{"dateTime":"2026-12-20T00:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-20T01:00:00.0000000","timeZone":"UTC"}"#
    let exception =
      #"{"id":"one","type":"exception","seriesMasterId":"series","originalStart":"2026-12-19T00:00:00Z","#
      + time + "}"
    let other = [#""type":"seriesMaster""#, #""isAllDay":true"#, #""isCancelled":true"#]
      .enumerated().map { index, flag in
        "{\"id\":\"ignored\(index)\",\(flag),\(time)}"
      }
    let moved = exception.replacingOccurrences(of: "\"one\"", with: "\"two\"").replacingOccurrences(
      of: "00:00:00.0000000", with: "00:10:00.0000000")
    let http = CalendarScript(
      "{\"value\":[" + ([exception] + other).joined(separator: ",") + "]}", "{\"value\":[\(moved)]}"
    )
    let graph = OutlookCalendar(api: .init(http: http, token: "T"))
    let resource = CalendarResource(id: "a", name: "学习")
    let first = try await graph.events(in: resource, connectionID: id, window: window)
    let second = try await graph.events(in: resource, connectionID: id, window: window)
    XCTAssertEqual(first.count, 1)
    XCTAssertEqual(first.first?.id, second.first?.id)
    XCTAssertEqual(first.first?.start, window.start.addingTimeInterval(-1800))
    XCTAssertEqual(second.first?.start, window.start.addingTimeInterval(-1200))
  }
  func testOutlookPaginationPreservesHeadersAndRejectsOtherOrigins() async throws {
    let next = "https://graph.microsoft.com/v1.0/me/calendars/a/calendarView?$skiptoken=z%2B%2F%3D"
    let http = CalendarScript(
      "{\"value\":[],\"@odata.nextLink\":\"\(next)\"}", try sample("outlook"),
      #"{"value":[],"@odata.nextLink":"https://untrusted.invalid/"}"#)
    let graph = OutlookCalendar(api: .init(http: http, token: "access"))
    let resource = CalendarResource(id: "a", name: "学习")
    let events = try await graph.events(in: resource, connectionID: id, window: window)
    XCTAssertEqual(events.count, 1)
    let first = await http.requests
    XCTAssertEqual(first.last?.url?.absoluteString, next)
    for request in first {
      XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer access")
      XCTAssertEqual(
        request.value(forHTTPHeaderField: "Prefer"),
        #"outlook.timezone="UTC", IdType="ImmutableId""#)
    }
    do {
      _ = try await graph.calendars()
      XCTFail("Foreign nextLink accepted")
    } catch { XCTAssertEqual(error as? CalendarAPIError, .invalidResponse) }
    let all = await http.requests
    XCTAssertEqual(all.count, 3)
  }
  func testOutlookDirectoryAndNonDefaultWindow() async throws {
    let link = "https://graph.microsoft.com/v1.0/me/calendars?$skiptoken=1%2B2"
    let http = CalendarScript(
      "{\"value\":[{\"id\":\"default\",\"name\":\"默认\"}],\"@odata.nextLink\":\"\(link)\"}",
      #"{"value":[{"id":"other=","name":"学习"}]}"#, try sample("outlook"))
    let graph = OutlookCalendar(api: .init(http: http, token: "access"))
    let resources = try await graph.calendars()
    XCTAssertEqual(resources.map(\.id), ["default", "other="])
    let chosen = try XCTUnwrap(resources.last)
    let events = try await graph.events(in: chosen, connectionID: id, window: window)
    XCTAssertEqual(events.map(\.title), ["口语"])
    let requests = await http.requests
    XCTAssertEqual(requests.count, 3)
    let url = try XCTUnwrap(requests.last?.url)
    XCTAssertEqual(url.path, "/v1.0/me/calendars/other=/calendarView")
    XCTAssertEqual(fields(url)["startDateTime"], "2026-12-20T00:30:00Z")
    XCTAssertEqual(fields(url)["endDateTime"], "2026-12-27T00:30:00Z")
  }
  @MainActor
  func testOutlookConsentAndRefresh() async throws {
    let http = CalendarScript(
      #"{"access_token":"A","refresh_token":"R","expires_in":3600}"#,
      #"{"access_token":"B","refresh_token":"next","expires_in":3600}"#)
    let browser = ConsentBrowser()
    let oauth = CalendarOAuth(client: .microsoft, clientID: "client", http: http)
    let token = try await oauth.authorize(using: CalendarAuthorization(), browser: browser)
    XCTAssertEqual(token.accessToken, "A")
    let url = try XCTUnwrap(browser.opened)
    XCTAssertEqual(url.host, "login.microsoftonline.com")
    XCTAssertEqual(url.path, "/common/oauth2/v2.0/authorize")
    let params = fields(url)
    XCTAssertEqual(params["scope"], "Calendars.Read offline_access")
    XCTAssertEqual(params["redirect_uri"], "http://localhost:38210/")
    XCTAssertEqual(params["code_challenge_method"], "S256")
    XCTAssertNil(params["access_type"])
    let next = try await oauth.refresh("R")
    XCTAssertEqual(next.refreshToken, "next")
    let requests = await http.requests
    XCTAssertEqual(
      requests.map { $0.url?.absoluteString },
      Array(repeating: "https://login.microsoftonline.com/common/oauth2/v2.0/token", count: 2))
    let body = try form(try XCTUnwrap(requests.first))
    XCTAssertEqual(body["redirect_uri"], params["redirect_uri"])
    XCTAssertEqual(body["code"], "a+b&c=")
    XCTAssertNotNil(body["code_verifier"])
  }
  func testGoogleDescriptionMatchesOnlyVisibleText() async throws {
    let sample = try sample("google").replacingOccurrences(
      of: "<b>#jp</b>",
      with:
        "<style>#css</style><script>#script</script><p><b>&#35;jp</b></p><a href='https://example.invalid/#secret'>口语</a><img src='https://example.invalid/track'>"
    )
    let google = GoogleCalendar(api: .init(http: CalendarScript(sample), token: "T"))
    let events = try await google.events(
      in: .init(id: "g", name: "学习"), connectionID: id, window: window)
    let notes = try XCTUnwrap(events.first?.notes)
    XCTAssertEqual(notes.split(whereSeparator: \.isWhitespace), ["#jp", "口语"])
  }
  func testGoogleMovedOccurrenceAndExcludedRecords() async throws {
    let current =
      #"{"id":"one","recurringEventId":"series","originalStartTime":{"dateTime":"2026-12-19T00:00:00Z"},"start":{"dateTime":"2026-12-20T09:00:00+09:00"},"end":{"dateTime":"2026-12-20T10:00:00+09:00"}}"#
    let excluded = [#""status":"cancelled""#, #""endTimeUnspecified":true"#].map {
      "{" + $0 + ","
        + String(current.dropFirst()).replacingOccurrences(of: "one", with: "other")
        .replacingOccurrences(of: "series", with: "ignored")
    }
    let allDay = #"{"id":"day","start":{"date":"2026-12-20"},"end":{"date":"2026-12-21"}}"#
    let moved = current.replacingOccurrences(of: "09:00:00+", with: "09:15:00+")
      .replacingOccurrences(of: "\"one\"", with: "\"two\"")
    let http = CalendarScript(
      "{\"items\":[" + ([current, allDay] + excluded).joined(separator: ",") + "]}",
      "{\"items\":[\(moved)]}")
    let google = GoogleCalendar(api: .init(http: http, token: "T"))
    let resource = CalendarResource(id: "a", name: "学习")
    let first = try await google.events(in: resource, connectionID: id, window: window)
    let second = try await google.events(in: resource, connectionID: id, window: window)
    XCTAssertEqual(first.count, 1)
    XCTAssertEqual(second.count, 1)
    XCTAssertEqual(first.first?.id, second.first?.id)
    XCTAssertEqual(first.first?.start, window.start.addingTimeInterval(-1800))
    XCTAssertEqual(second.first?.start, window.start.addingTimeInterval(-900))
  }
  private let window = CalendarWindow(start: Date(timeIntervalSince1970: 1_797_726_600))
  private let id = UUID()

  private func sample(_ name: String) throws -> String {
    let file = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: name, withExtension: "json", subdirectory: "calendars"))
    return try String(contentsOf: file, encoding: .utf8)
  }

  func testGoogleEmptyPageAndSelectedCalendar() async throws {
    let http = CalendarScript(#"{"items":[],"nextPageToken":"second"}"#, try sample("google"))
    let google = GoogleCalendar(api: CalendarAPI(http: http, token: "T"))
    let result = try await google.events(
      in: .init(id: "a/b@example.com", name: "学习"), connectionID: id, window: window)
    XCTAssertEqual(result.map(\.title), ["口语"])
    let requests = await http.requests
    XCTAssertEqual(requests.count, 2)
    for request in requests {
      let url = try XCTUnwrap(request.url)
      XCTAssertTrue(
        url.absoluteString.contains("/calendar/v3/calendars/a%2Fb%40example.com/events?"))
      let query = fields(url)
      XCTAssertEqual(query["singleEvents"], "true")
      XCTAssertEqual(query["showDeleted"], "false")
      XCTAssertEqual(query["timeMin"], "2026-12-20T00:30:00Z")
      XCTAssertEqual(query["timeMax"], "2026-12-27T00:30:00Z")
    }
    XCTAssertEqual(fields(try XCTUnwrap(requests.last?.url))["pageToken"], "second")
  }
  func testGoogleCalendarDirectory() async throws {
    let http = CalendarScript(
      #"{"items":[{"id":"a","summary":"work","summaryOverride":"学习"}],"nextPageToken":"x+y&z"}"#,
      #"{"items":[{"id":"b","summary":"学习"}]}"#)
    let provider = GoogleCalendar(api: CalendarAPI(http: http, token: "access"))
    let directory = try await provider.calendars()
    XCTAssertEqual(directory, [.init(id: "a", name: "学习"), .init(id: "b", name: "学习")])
    let requests = await http.requests
    XCTAssertEqual(requests.count, 2)
    let first = try XCTUnwrap(requests.first)
    XCTAssertEqual(first.url?.path, "/calendar/v3/users/me/calendarList")
    XCTAssertEqual(first.value(forHTTPHeaderField: "Authorization"), "Bearer access")
    XCTAssertEqual(fields(try XCTUnwrap(first.url))["minAccessRole"], "reader")
    XCTAssertEqual(fields(try XCTUnwrap(requests.last?.url))["pageToken"], "x+y&z")
  }
  @MainActor
  func testGoogleConsentAndCodeExchange() async throws {
    let http = CalendarScript(
      #"{"access_token":"A","refresh_token":"R","expires_in":3600}"#,
      #"{"access_token":"B","expires_in":3500}"#)
    let browser = ConsentBrowser()
    let oauth = CalendarOAuth(client: .google, clientID: "public-test", http: http)
    let token = try await oauth.authorize(using: CalendarAuthorization(), browser: browser)
    let url = try XCTUnwrap(browser.opened)
    XCTAssertEqual(url.host, "accounts.google.com")
    let params = fields(url)
    XCTAssertEqual(
      params["scope"],
      "https://www.googleapis.com/auth/calendar.calendarlist.readonly https://www.googleapis.com/auth/calendar.events.readonly"
    )
    XCTAssertEqual(params["redirect_uri"], "http://127.0.0.1:38210/")
    XCTAssertEqual(params["code_challenge_method"], "S256")
    XCTAssertEqual(params["access_type"], "offline")
    XCTAssertEqual(token.refreshToken, "R")
    let updated = try await oauth.refresh("R")
    XCTAssertEqual(updated.accessToken, "B")
    let requests = await http.requests
    XCTAssertEqual(
      requests.map { $0.url?.absoluteString },
      Array(repeating: "https://oauth2.googleapis.com/token", count: 2))
    let form = try form(requests[0])
    XCTAssertEqual(form["code"], "a+b&c=")
    XCTAssertEqual(form["redirect_uri"], params["redirect_uri"])
    XCTAssertEqual(form["client_id"], "public-test")
    let verifier = try XCTUnwrap(form["code_verifier"])
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    XCTAssertEqual(challenge, params["code_challenge"])
    XCTAssertEqual(try self.form(requests[1])["refresh_token"], "R")
  }

  private func form(_ request: URLRequest) throws -> [String: String] {
    XCTAssertEqual(request.httpMethod, "POST")
    let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
    let values = fields(
      try XCTUnwrap(
        URL(string: "https://example.invalid/?" + body.replacingOccurrences(of: "+", with: "%20"))))
    XCTAssertNil(values["client_secret"])
    return values
  }
}
