import FocusCore
import XCTest
import os

@testable import Ytiv

private final class DAVSecretStore: CalendarSecretStore {
  private let state = OSAllocatedUnfairLock(
    initialState: (tokens: [UUID: CalendarToken](), reads: 0))

  var reads: Int { state.withLock { $0.reads } }

  func read(_ id: UUID) -> CalendarToken? {
    state.withLock {
      $0.reads += 1
      return $0.tokens[id]
    }
  }

  func write(_ token: CalendarToken, for id: UUID) {
    state.withLock { $0.tokens[id] = token }
  }

  func delete(_ id: UUID) {
    state.withLock { $0.tokens[id] = nil }
  }
}

private final class DAVProtocol: URLProtocol {
  static var responses: [(Int, String)] = []
  static var requests: [URLRequest] = []

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    Self.requests.append(request)
    guard let url = request.url, !Self.responses.isEmpty else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    let (code, text) = Self.responses.removeFirst()
    let headers = code == 302 ? ["Location": text] : ["Retry-After": "45"]
    let reply = HTTPURLResponse(
      url: url, statusCode: code, httpVersion: nil, headerFields: headers)!
    client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(text.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
}

final class CalDAVTests: XCTestCase {
  private let base = "https://dav.example.org"
  private var samples = [String: String]()

  override func setUpWithError() throws {
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(
        forResource: "caldav", withExtension: "json", subdirectory: "calendars"))
    samples = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    DAVProtocol.requests = []
    DAVProtocol.responses = []
  }

  private func client(_ path: String) throws -> CalDAVClient {
    let account = try CalDAVAccount(server: base + path, username: "demo", password: "synthetic")
    return CalDAVClient(account: account, protocolClass: DAVProtocol.self)
  }

  func testRejectsUnsafeDiscoveryAndClassifiesFailures() async throws {
    for address in [
      "http://dav.example.org", "https://name:password@dav.example.org", base + "/?secret=x",
    ] {
      XCTAssertThrowsError(try CalDAVAccount(server: address, username: "demo", password: "test"))
    }
    for response in [
      (302, "https://other.example.org/"), (302, "//dav.example.org:8443/"),
      (207, samples["entry"]!.replacingOccurrences(of: "/user/", with: "https://else.test/")),
      (207, "<!DOCTYPE d:multistatus>" + samples["direct"]!),
      (207, samples["direct"]!.replacingOccurrences(of: "200 OK", with: "403 Forbidden")),
    ] {
      DAVProtocol.responses = [response]
      DAVProtocol.requests = []
      do {
        _ = try await client("/dav/").calendars()
        XCTFail("Accepted unsafe response")
      } catch { XCTAssertEqual(DAVProtocol.requests.count, 1) }
    }
    DAVProtocol.responses = [(401, ""), (429, "")]
    do {
      _ = try await client("/dav/").calendars()
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    do {
      _ = try await client("/dav/").calendars()
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarAPIError, .limited(45)) }
    DAVProtocol.responses = [(405, ""), (207, samples["direct"]!)]
    let fallback = try await client("").calendars()
    XCTAssertEqual(fallback.count, 1)
    XCTAssertEqual(DAVProtocol.requests.last?.url?.path, "/")
  }

  func testExpandedWindowKeepsOccurrenceAndText() async throws {
    let client = try client("/home/work/")
    let start = Date(timeIntervalSince1970: 1_797_724_800)
    let window = CalendarWindow(start: start)
    let key = UUID()
    DAVProtocol.responses = ["direct", "events", "events", "empty", "unexpanded"].map {
      (207, samples[$0]!)
    }
    DAVProtocol.responses[2].1 = samples["events"]!.replacingOccurrences(
      of: "DTSTART:20261220T003000Z", with: "DTSTART:20261220T004500Z")
    let calendars = try await client.calendars()
    let work = try XCTUnwrap(calendars.first)
    let events = try await client.events(in: work, connectionID: key, window: window)
    XCTAssertEqual(events.map { $0.start.timeIntervalSince(start) }, [1800, 86400, -1800])
    XCTAssertEqual(events.map { $0.end.timeIntervalSince(start) }, [5400, 90000, 1800])
    XCTAssertEqual(Set(events.map(\.id)).count, 3)
    let first = try XCTUnwrap(events.first)
    XCTAssertEqual(first.title, "Draft, report")
    XCTAssertEqual(first.notes, "Intro\n#write")
    XCTAssertEqual(first.calendarName, "Writing")
    let moved = try await client.events(in: work, connectionID: key, window: window)
    XCTAssertEqual(moved.first?.id, first.id)
    XCTAssertNotEqual(moved.first?.start, first.start)
    let empty = try await client.events(in: work, connectionID: key, window: window)
    XCTAssertTrue(empty.isEmpty)
    do {
      _ = try await client.events(in: work, connectionID: key, window: window)
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarAPIError, .incomplete) }
    XCTAssertEqual(
      DAVProtocol.requests.map(\.httpMethod), ["PROPFIND", "REPORT", "REPORT", "REPORT", "REPORT"])
    XCTAssertTrue(
      DAVProtocol.requests.allSatisfy { $0.url?.absoluteString == base + "/home/work/" })
  }

  func testConcurrentReadsReplacementAndRemoval() async throws {
    let store = DAVSecretStore()
    let credentials = CalendarCredentials(store: store)
    let id = UUID()
    let account = try CalDAVAccount(server: base, username: "first", password: "synthetic")
    store.write(CalendarToken(accessToken: "", calDAV: account), for: id)
    async let first = credentials.calDAVAccount(for: id)
    async let second = credentials.calDAVAccount(for: id)
    let accounts = try await [first, second]
    XCTAssertTrue(accounts.allSatisfy { $0 == account })
    XCTAssertEqual(store.reads, 1)

    let replacement = try CalDAVAccount(server: base, username: "second", password: "synthetic")
    try await credentials.save(CalendarToken(accessToken: "", calDAV: replacement), for: id)
    let updated = try await credentials.calDAVAccount(for: id)
    XCTAssertTrue(updated == replacement)
    try await credentials.remove(id)
    do {
      _ = try await credentials.calDAVAccount(for: id)
      XCTFail("删除连接后不得返回缓存凭据")
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
  }

  @MainActor
  func testSavedSelectionAndPollsReadCredentialsOnce() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = DAVSecretStore()
    let initial = CalendarSources(directory: folder, credentials: CalendarCredentials(store: store))
    let account = try CalDAVAccount(
      server: base + "/home/work/", username: "demo", password: "synthetic")
    let first = CloudCalendarFeed(sources: initial, davProtocol: DAVProtocol.self)
    DAVProtocol.responses = ["direct", "direct", "direct", "empty", "empty", "empty"].map {
      (207, samples[$0]!)
    }
    let draft = try await first.prepareCalDAV(account)
    try await first.confirm(draft, resourceIDs: draft.resources.map(\.id))
    initial.setEnabled(true)
    try initial.select(.apple)

    let restored = CalendarSources(
      directory: folder, credentials: CalendarCredentials(store: store))
    let feed = CloudCalendarFeed(sources: restored, davProtocol: DAVProtocol.self)
    try await feed.activate(.caldav)
    for second in [0.0, 60, 120] {
      _ = try await feed.events(at: Date(timeIntervalSince1970: 1_797_724_800 + second))
    }
    XCTAssertEqual(store.reads, 1)
    XCTAssertTrue(DAVProtocol.responses.isEmpty)
  }

  @MainActor
  func testOnlyAuthenticationRejectionForcesNewCredentialRead() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = DAVSecretStore()
    let sources = CalendarSources(directory: folder, credentials: CalendarCredentials(store: store))
    let feed = CloudCalendarFeed(sources: sources, davProtocol: DAVProtocol.self)
    let account = try CalDAVAccount(
      server: base + "/home/work/", username: "demo", password: "test")
    try await sources.connect(
      .caldav, token: CalendarToken(accessToken: "", calDAV: account), resourceIDs: ["work"])
    DAVProtocol.responses = [(408, ""), (401, ""), (207, samples["direct"]!)]
    do {
      _ = try await feed.edit(.caldav)
      XCTFail("服务器错误不能作为成功处理")
    } catch { XCTAssertEqual(error as? CalendarAPIError, .http(408)) }
    do {
      _ = try await feed.edit(.caldav)
      XCTFail("认证失败应提示重连")
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    XCTAssertEqual(store.reads, 0)
    _ = try await feed.edit(.caldav)
    XCTAssertEqual(store.reads, 1)
  }

  @MainActor
  func testPollReusesOnlyValidDirectoryAndAlwaysReadsEvents() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: folder, credentials: CalendarCredentials(store: store))
    let feed = CloudCalendarFeed(sources: sources, client: nil, davProtocol: DAVProtocol.self)
    let account = try CalDAVAccount(
      server: base + "/home/work/", username: "demo", password: "synthetic")
    DAVProtocol.responses = [(207, samples["direct"]!)]
    let draft = try await feed.prepareCalDAV(account)
    try await feed.confirm(draft, resourceIDs: draft.resources.map(\.id))
    let id = try XCTUnwrap(sources.connection(for: .caldav)?.id)
    defer { try? store.delete(id) }
    sources.setEnabled(true)
    let start = Date(timeIntervalSince1970: 1_797_724_800)
    func poll(_ second: Double, discover: Bool, body: String, count: Int = 0) async throws {
      DAVProtocol.requests = []
      DAVProtocol.responses = discover ? [(207, samples["direct"]!)] : []
      DAVProtocol.responses.append(body == "gone" ? (404, "") : (207, samples[body]!))
      do {
        let events = try await feed.events(at: start.addingTimeInterval(second))
        XCTAssertEqual(events.count, count)
        XCTAssertNotEqual(body, "gone")
      } catch {
        guard body == "gone" else { throw error }
        XCTAssertEqual(error as? CalendarAPIError, .missingResource)
      }
      XCTAssertEqual(
        DAVProtocol.requests.map(\.httpMethod), discover ? ["PROPFIND", "REPORT"] : ["REPORT"])
    }
    try await poll(0, discover: true, body: "events", count: 3)
    try await poll(60, discover: false, body: "empty")
    // The moving seven-day window now includes the event at the original upper bound.
    try await poll(299, discover: false, body: "events", count: 4)
    try await poll(300, discover: true, body: "empty")
    try await poll(360, discover: false, body: "gone")
    try await poll(420, discover: true, body: "events", count: 4)
    try sources.select(.apple)
    try sources.select(.caldav)
    try await poll(480, discover: true, body: "empty")
  }

  @MainActor
  func testConfirmRestoreSwitchAndRevoke() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let account = try CalDAVAccount(
      server: base + "/home/work/", username: "demo", password: "synthetic")
    let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
    let initial = CalendarSources(
      directory: folder, defaults: defaults, credentials: CalendarCredentials(store: store))
    initial.setEnabled(false)
    let first = CloudCalendarFeed(sources: initial, client: nil, davProtocol: DAVProtocol.self)
    DAVProtocol.responses =
      ["direct", "direct", "events", "direct"].map { (207, samples[$0]!) } + [(401, "")]
    let draft = try await first.prepareCalDAV(account)
    XCTAssertEqual(initial.selectedSource, .apple)
    XCTAssertNil(initial.connection(for: .caldav))
    try await first.confirm(draft, resourceIDs: draft.resources.map(\.id))
    let id = try XCTUnwrap(initial.connection(for: .caldav)?.id)
    defer { try? store.delete(id) }
    XCTAssertNotNil(try store.read(id))
    XCTAssertFalse(initial.enabled)
    initial.setEnabled(true)
    let saved = try String(
      contentsOf: folder.appendingPathComponent("calendar-source.json"), encoding: .utf8)
    for value in ["synthetic", "demo", "dav.example.org", "/home/work/"] {
      XCTAssertFalse(saved.contains(value))
    }
    let restored = CalendarSources(
      directory: folder, credentials: CalendarCredentials(store: store))
    let feed = CloudCalendarFeed(sources: restored, client: nil, davProtocol: DAVProtocol.self)
    let now = Date(timeIntervalSince1970: 1_797_724_800)
    let events = try await feed.events(at: now)
    XCTAssertEqual(events.count, 3)
    try restored.select(.apple)
    let inactive = try await feed.events(at: now)
    XCTAssertTrue(inactive.isEmpty)
    try await feed.activate(.caldav)
    do {
      _ = try await feed.events(at: now)
      XCTFail()
    } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    XCTAssertEqual(restored.selectedSource, .caldav)
    try await restored.disconnect(.caldav)
    XCTAssertNil(try store.read(id))
    XCTAssertNil(restored.selectedSource)
    XCTAssertFalse(restored.enabled)
  }

  func testForbiddenSiblingDoesNotHideReadableCalendarOrTruncateReport() async throws {
    let service = try client("/user/")
    DAVProtocol.responses = ["principal", "partialHome", "partialReport", "invalidReport"].map {
      (207, samples[$0]!)
    }
    let resources = try await service.calendars()
    let work = try XCTUnwrap(resources.first)
    XCTAssertEqual(resources.count, 1)
    for _ in 0..<2 {
      do {
        _ = try await service.events(
          in: work, connectionID: UUID(),
          window: CalendarWindow(start: Date(timeIntervalSince1970: 1_797_724_800)))
        XCTFail("Partial results must be retried")
      } catch { XCTAssertEqual(error as? CalendarAPIError, .incomplete) }
    }
  }

  func testDiscoverAndSelectEventCollections() async throws {
    DAVProtocol.responses =
      [(302, "/dav/")] + ["entry", "principal", "home"].map { (207, samples[$0]!) }
    let calendars = try await client("").calendars()
    XCTAssertEqual(calendars.map(\.name), ["Writing"])
    XCTAssertEqual(
      DAVProtocol.requests.map { $0.url?.absoluteString },
      ["/.well-known/caldav", "/dav/", "/user/", "/home/"].map { base + $0 })
    XCTAssertEqual(
      DAVProtocol.requests.map { $0.value(forHTTPHeaderField: "Depth") }, ["0", "0", "0", "1"])
    XCTAssertTrue(DAVProtocol.requests.allSatisfy { $0.httpMethod == "PROPFIND" })
    DAVProtocol.responses = [(207, samples["direct"]!)]
    let direct = try await client("/home/work/").calendars()
    XCTAssertEqual(calendars, direct)
    XCTAssertFalse(try XCTUnwrap(calendars.first).id.contains("/"))
  }
}
