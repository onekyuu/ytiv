import CryptoKit
import FocusCore
import XCTest

@testable import Ytiv

private actor CalendarScript: CalendarTransport {
  private let headers: [String: String]
  private var replies: [(Int, String)]
  private(set) var requests: [URLRequest] = []

  init(sequence: [(Int, String)]) {
    headers = [:]
    replies = sequence
  }
  init(_ replies: String...) {
    headers = [:]
    self.replies = replies.map { (200, $0) }
  }
  init(status: Int, body: String = "{}", headers: [String: String] = [:]) {
    self.headers = headers
    replies = [(status, body)]
  }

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
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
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
  private let testClient = CalendarOAuth.Client(id: "public-test", secret: "synthetic-desktop-secret")

  @MainActor
  func testRestartAndSwitchBackRefreshesOnlySelectedAccount() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google, token: .init(accessToken: "expired", refreshToken: "R", expiresAt: .distantPast),
      resourceIDs: ["g"])
    let google = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(google.id) }
    try sources.select(.apple)
    sources.setEnabled(true)
    let restarted = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let directory = #"{"items":[{"id":"g","summary":"学习"}]}"#
    let http = CalendarScript(
      #"{"access_token":"renewed","expires_in":3600}"#, directory, directory, try sample("google"))
    let cloud = CloudCalendarFeed(sources: restarted, http: http, client: testClient)
    let initial = try await cloud.events(at: window.start)
    XCTAssertTrue(initial.isEmpty)
    XCTAssertEqual(try store.read(google.id)?.accessToken, "expired")
    try await cloud.activate(.google)
    let result = try await cloud.events(at: window.start)
    XCTAssertEqual(result.first?.calendarName, "学习")
    XCTAssertEqual(restarted.connection(for: .google), google)
    let calls = await http.requests
    XCTAssertEqual(
      calls.compactMap { $0.url?.host },
      [
        "oauth2.googleapis.com", "www.googleapis.com",
        "www.googleapis.com", "www.googleapis.com",
      ])
  }
  @MainActor
  func testCatalogAndSwitchBackRespectConnectionRateLimit() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google, token: .init(accessToken: "a", refreshToken: "b", expiresAt: .distantFuture),
      resourceIDs: ["id"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    let http = CalendarScript(status: 429, headers: ["Retry-After": "180"])
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    sources.setEnabled(true)
    do {
      _ = try await cloud.events(at: window.start)
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarAPIError, .limited(180)) }
    try sources.select(.apple)
    do {
      try await cloud.activate(.google)
      XCTFail()
    } catch {
      guard case CalendarAPIError.limited = error else { return XCTFail("Unexpected retry") }
    }
    XCTAssertEqual(sources.selectedSource, .apple)
    let calls = await http.requests
    XCTAssertEqual(calls.count, 1)
  }
  func testExpiredPageBudgetCannotSendAnotherPage() async throws {
    let http = CalendarScript(#"{"items":[]}"#)
    let api = CalendarAPI(
      http: http, token: "T", deadline: ContinuousClock.now.advanced(by: .seconds(-1)))
    do {
      _ = try await GoogleCalendar(api: api).calendars()
      XCTFail()
    } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
    let requests = await http.requests
    XCTAssertTrue(requests.isEmpty)
  }
  @MainActor
  func testMissingCalendarDoesNotDiscardAnotherSelectedCalendar() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google, token: .init(accessToken: "T", refreshToken: "R", expiresAt: .distantFuture),
      resourceIDs: ["removed", "existing"])
    let id = try XCTUnwrap(sources.connection(for: .google)?.id)
    defer { try? store.delete(id) }
    sources.setEnabled(true)
    let http = CalendarScript(
      #"{"items":[{"id":"existing","summary":"学习"}]}"#, try sample("google"))
    let feed = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let events = try await feed.events(at: window.start)
    XCTAssertEqual(events.map(\.title), ["口语"])
    let calls = await http.requests
    XCTAssertEqual(calls.count, 2)
    XCTAssertFalse(calls.contains { $0.url?.path.contains("removed") == true })
  }
  @MainActor
  func testManageSavedCalendarsWithoutReauthorization() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let token = CalendarToken(accessToken: "out", refreshToken: "R", expiresAt: .distantFuture)
    try await sources.connect(.google, token: token, resourceIDs: ["a"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    sources.setEnabled(false)
    try sources.select(.apple)
    let http = CalendarScript(#"{"items":[{"id":"a","summary":"个人"},{"id":"b","summary":"工作"}]}"#)
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let existing = try await cloud.edit(.google)
    XCTAssertEqual(sources.selectedSource, .apple)
    try await cloud.confirm(existing, resourceIDs: ["b"])
    XCTAssertFalse(sources.enabled)
    let restored = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    XCTAssertEqual(restored.selectedSource, .google)
    XCTAssertEqual(restored.connection(for: .google)?.resourceIDs, ["b"])
    XCTAssertEqual(restored.connection(for: .google)?.id, saved.id)
    XCTAssertEqual(try store.read(saved.id), token)
  }
  @MainActor
  func testDirectoryRenameUpdatesCandidatesWithoutChangingRules() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google, token: .init(accessToken: "T", refreshToken: "R", expiresAt: .distantFuture),
      resourceIDs: ["a", "b"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    let original =
      #"{"items":[{"id":"a","summary":"学习"},{"id":"b","summary":"学习"},{"id":"hidden","summary":"隐藏"}]}"#
    let changed = original.replacingOccurrences(of: "学习", with: "课程")
    let http = CalendarScript(original, changed)
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let input = CalendarInput(sources: sources, cloud: cloud)
    let profileFile = dir.appendingPathComponent("settings.json")
    let settings = Data("unchanged".utf8)
    try settings.write(to: profileFile)
    let before = try await input.names()
    XCTAssertEqual(before, ["学习"])
    let after = try await input.names()
    XCTAssertEqual(after, ["课程"])
    XCTAssertNotNil(sources.renameNotice)
    XCTAssertEqual(try Data(contentsOf: profileFile), settings)
  }
  @MainActor
  func testSensitiveValuesNeverReachConfigurationDiagnosticsOrChrome() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let secret = "private-marker"
    try await sources.connect(
      .google, token: .init(accessToken: secret, refreshToken: "r", expiresAt: .distantFuture),
      resourceIDs: ["work"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    sources.setEnabled(true)
    let event = try sample("google").replacingOccurrences(of: "口语", with: secret)
      .replacingOccurrences(of: "#jp", with: "#jp " + secret)
    let http = CalendarScript(sequence: [
      (200, #"{"items":[{"id":"work","summary":"学习"}]}"#), (200, event), (503, secret),
    ])
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let input = CalendarInput(sources: sources, cloud: cloud)
    var profile = FocusProfile(name: "面试")
    profile.tags = ["#jp"]
    profile.websiteMode = .block
    profile.domains = ["video.test"]
    let monitor = FocusMonitor(
      profiles: { [profile] }, now: { self.window.start }, read: input.events)
    monitor.calendarSource = { .google }
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.event.title, secret)
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    let chrome = ChromeSession(monitor: monitor)
    for _ in 0..<2 {
      let message = try XCTUnwrap(chrome.reply(to: sync))
      XCTAssertFalse(String(decoding: message, as: UTF8.self).contains(secret))
      await monitor.refresh()
    }
    XCTAssertFalse(try XCTUnwrap(input.issue).contains(secret))
    for file in try FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil)
    {
      XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains(secret))
    }
    let requests = await http.requests
    XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "GET" })
  }
  @MainActor
  func testSavedConnectionRevalidatesOnceAfter401WithoutReplacingOriginalOnFailure() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google, token: .init(accessToken: "old", refreshToken: "refresh", expiresAt: .distantFuture),
      resourceIDs: ["one"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    try sources.select(.apple)
    let grant = #"{"access_token":"new","expires_in":3600}"#
    let http = CalendarScript(sequence: [
      (401, "{}"), (200, grant), (200, #"{"items":[{"id":"one","summary":"学习"}]}"#), (401, "{}"),
      (200, grant), (401, "{}"),
    ])
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let names = try await cloud.resourceNames(for: .google)
    XCTAssertEqual(names, ["学习"])
    XCTAssertEqual(try store.read(saved.id)?.refreshToken, "refresh")
    do {
      _ = try await cloud.resourceNames(for: .google)
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    XCTAssertEqual(sources.selectedSource, .apple)
    let requests = await http.requests
    XCTAssertEqual(requests.count, 6)
  }
  func testGoogleRateLimitDiffersFromRevokedPermission() async throws {
    let json = #"{"error":{"errors":[{"reason":"rateLimitExceeded"}]}}"#
    for (status, body, expected) in [
      (403, json, CalendarAPIError.limited(90)), (429, "{}", .limited(90)), (403, "{}", .http(403)),
    ] {
      let service = CalendarScript(status: status, body: body, headers: ["Retry-After": "90"])
      let google = GoogleCalendar(api: .init(http: service, token: "T"))
      do {
        _ = try await google.calendars()
        XCTFail()
      } catch { XCTAssertEqual(error as? CalendarAPIError, expected) }
    }
  }
  @MainActor
  func testCancelledOrInvalidSelectionKeepsActiveChoiceAndCredentials() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let token = CalendarToken(accessToken: "original", refreshToken: "r", expiresAt: .distantFuture)
    try await sources.connect(.google, token: token, resourceIDs: ["work"])
    let saved = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(saved.id) }
    sources.setEnabled(true)
    let http = CalendarScript(#"{"items":[{"id":"table","summary":"作业"}]}"#)
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
    let pending = try await cloud.edit(.google)
    do {
      try await cloud.confirm(pending, resourceIDs: ["other"])
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarAPIError, .missingResource) }
    let work = Task { try await cloud.confirm(pending, resourceIDs: ["table"]) }
    work.cancel()
    do {
      try await work.value
      XCTFail()
    } catch { XCTAssertTrue(error is CancellationError) }
    let requests = await http.requests
    XCTAssertEqual(requests.count, 1)
    XCTAssertEqual(sources.selectedSource, .google)
    XCTAssertTrue(sources.enabled)
    XCTAssertEqual(try store.read(saved.id), token)
    let file = dir.appendingPathComponent("calendar-source.json")
    try FileManager.default.moveItem(at: file, to: dir.appendingPathComponent("backup"))
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    XCTAssertThrowsError(try sources.select(.apple))
    XCTAssertEqual(sources.selectedSource, .google)
    XCTAssertEqual(try store.read(saved.id), token)
  }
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

  func testGoogleClientErrorsAreActionableAndRedacted() async throws {
    for (status, body) in [
      (400, #"{"error":"invalid_request","error_description":"client_secret is missing."}"#),
      (401, #"{"error":"invalid_client","error_description":"private-marker"}"#),
    ] {
      let oauth = CalendarOAuth(client: testClient, http: CalendarScript(status: status, body: body))
      do {
        _ = try await oauth.refresh("synthetic")
        XCTFail("Rejected client must not receive a token")
      } catch {
        XCTAssertTrue(error.localizedDescription.contains("Google 客户端"))
        XCTAssertFalse(error.localizedDescription.contains("private-marker"))
      }
    }
  }

  func testOAuthRefreshRejectsInvalidGrantAndKeepsTransientFailureDistinct() async throws {
    let rejected = CalendarOAuth(
      client: testClient,
      http: CalendarScript(status: 400, body: #"{"error":"invalid_grant"}"#))
    do {
      _ = try await rejected.refresh("R")
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    let retry = CalendarOAuth(client: testClient, http: CalendarScript(status: 503))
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
    let cloud = CloudCalendarFeed(sources: sources, http: http, client: testClient)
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
    let file = SettingsFile(url: dir.appendingPathComponent("settings.json"))
    var profile = FocusProfile(name: "口语练习")
    profile.tags = ["#jp"]
    profile.websiteMode = .block
    profile.domains = ["video.test"]
    var settings = FocusSettings()
    settings.profiles = [profile]
    try file.save(settings)
    let original = try Data(contentsOf: file.url)
    let grant = #"{"access_token":"google","refresh_token":"r","expires_in":3600}"#
    let directory = #"{"items":[{"id":"ignored","summary":"学习"},{"id":"keep","summary":"学习"}]}"#
    let http = CalendarScript(
      grant, directory, directory, try sample("google"), directory, directory, try sample("google"))
    func reopen(_ expected: CalendarSource) -> (CalendarSources, CloudCalendarFeed) {
      let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
      XCTAssertEqual(sources.selectedSource, expected)
      return (sources, CloudCalendarFeed(sources: sources, http: http, client: testClient))
    }

    var (sources, feed) = reopen(.apple)
    sources.setEnabled(false)
    defer {
      for source in CalendarSource.allCases {
        if let connection = sources.connection(for: source) { try? store.delete(connection.id) }
      }
    }
    let google = try await feed.authorize(browser: ConsentBrowser())
    XCTAssertEqual(sources.selectedSource, .apple)
    try await feed.confirm(google, resourceIDs: ["keep"])
    XCTAssertFalse(sources.enabled)
    sources.setEnabled(true)
    (sources, feed) = reopen(.google)
    let first = try await feed.events(at: window.start)
    // The Apple leg checks cloud silence without requesting permission to read personal calendars.
    try sources.select(.apple)
    (sources, feed) = reopen(.apple)
    let beforeApple = await http.requests.count
    let inactive = try await feed.events(at: window.start)
    let afterApple = await http.requests.count
    XCTAssertTrue(inactive.isEmpty)
    XCTAssertEqual(beforeApple, afterApple)
    try await feed.activate(.google)
    (sources, feed) = reopen(.google)
    let input = CalendarInput(sources: sources, cloud: feed)
    let again = try await input.events(at: window.start)
    let library = try file.load()
    let monitor = FocusMonitor(
      profiles: { library.profiles }, now: { self.window.start },
      access: { input.access }, read: { _ in again })
    monitor.calendarSource = { sources.activeSource }
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, profile.id)
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    let reply = try XCTUnwrap(ChromeSession(monitor: monitor).reply(to: sync))
    let state = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
    XCTAssertEqual(state["type"] as? String, "state")
    XCTAssertEqual(state["endMs"] as? Int64, 1_797_727_200_000)
    XCTAssertEqual(sources.selectedSource, .google)
    XCTAssertEqual(try Data(contentsOf: file.url), original)
    XCTAssertEqual(first.first?.id, again.first?.id)
    let expected = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(try sample("expected").utf8)) as? [String: Any])
    for events in [first, again] {
      XCTAssertEqual(events.count, 1)
      let event = try XCTUnwrap(events.first)
      XCTAssertEqual(event.calendarName, expected["calendarName"] as? String)
      XCTAssertEqual(event.title, expected["title"] as? String)
      XCTAssertEqual(event.notes, expected["notes"] as? String)
      XCTAssertEqual(event.start.ISO8601Format(), expected["start"] as? String)
      XCTAssertEqual(event.end.ISO8601Format(), expected["end"] as? String)
    }
    let calls = await http.requests
    XCTAssertEqual(calls.filter { $0.url?.path.hasSuffix("/token") == true }.count, 1)
    XCTAssertEqual(
      calls.compactMap { $0.value(forHTTPHeaderField: "Authorization") },
      [
        "Bearer google", "Bearer google", "Bearer google",
        "Bearer google", "Bearer google", "Bearer google",
      ])
    XCTAssertFalse(calls.contains { $0.url?.path.contains("ignored") == true })
    XCTAssertEqual(calls.last?.value(forHTTPHeaderField: "Authorization"), "Bearer google")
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
    let oauth = CalendarOAuth(client: testClient, http: http)
    let token = try await oauth.authorize(using: CalendarAuthorization(), browser: browser)
    let url = try XCTUnwrap(browser.opened)
    XCTAssertEqual(url.host, "accounts.google.com")
    let params = fields(url)
    XCTAssertEqual(params["client_id"], "public-test")
    XCTAssertNil(params["client_secret"])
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
    XCTAssertEqual(try self.form(requests[1])["client_id"], "public-test")
  }

  private func form(_ request: URLRequest) throws -> [String: String] {
    XCTAssertEqual(request.httpMethod, "POST")
    let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
    let values = fields(
      try XCTUnwrap(
        URL(string: "https://example.invalid/?" + body.replacingOccurrences(of: "+", with: "%20"))))
    XCTAssertTrue(values["client_secret"] == "synthetic-desktop-secret")
    return values
  }
}
