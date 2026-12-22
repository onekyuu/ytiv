import XCTest

@testable import Ytiv

final class CalendarCredentialTests: XCTestCase {
  @MainActor
  func testRetiredSourcesPauseWithoutLosingGoogleOrApple() async throws {
    XCTAssertEqual(CalendarSource.allCases, [.apple, .google, .caldav])
    for selected in ["outlook", "notion", "google", "apple"] {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: dir) }
      let google = UUID(), old = UUID(), other = UUID()
      let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
      let credentials = CalendarCredentials(store: store)
      defer { for id in [old, other, google] { try? store.delete(id) } }
      for id in [old, other, google] {
        try store.write(CalendarToken(accessToken: "synthetic"), for: id)
      }
      let file = dir.appendingPathComponent("calendar-source.json")
      let json = """
        {"version":1,"selectedSource":"\(selected)","enabled":true,"pendingDeletion":[],
         "resourceNames":{"notion":{"n":"old"},"google":{"g":"saved"}},
         "connections":{"google":{"id":"\(google)","resourceIDs":["g"]},
         "outlook":{"id":"\(old)","resourceIDs":["o"]},
         "notion":{"id":"\(other)","resourceIDs":["n"],"datePropertyID":"date"}}}
        """
      try Data(json.utf8).write(to: file)
      for _ in 0..<2 {
        let sources = CalendarSources(directory: dir, credentials: credentials)
        XCTAssertFalse(sources.loadFailed)
        let keep = ["apple", "google"].contains(selected)
        XCTAssertEqual(sources.enabled, keep)
        XCTAssertEqual(sources.selectedSource?.rawValue, keep ? selected : nil)
        XCTAssertEqual(sources.connection(for: .google)?.id, google)
        XCTAssertEqual(sources.pendingCleanup, [old, other])
      }
      let saved = try String(contentsOf: file, encoding: .utf8)
      XCTAssertFalse(saved.contains("notion") || saved.contains("outlook"))
      XCTAssertTrue(saved.contains("saved"))
      let migrated = CalendarSources(directory: dir, credentials: credentials)
      try await migrated.retryCleanup()
      XCTAssertNil(try store.read(old))
      XCTAssertNil(try store.read(other))
      XCTAssertNotNil(try store.read(google))
      XCTAssertTrue(migrated.pendingCleanup.isEmpty)
    }
  }

  @MainActor
  func testLateRefreshCanRotateOnlyTheStillSavedCredential() async throws {
    for disconnect in [false, true] {
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: dir) }
      let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
      let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
      try await sources.connect(
        .google, token: .init(accessToken: "expired", refreshToken: "old", expiresAt: .distantPast),
        resourceIDs: ["work"])
      let id = try XCTUnwrap(sources.connection(for: .google)?.id)
      defer { try? store.delete(id) }
      let started = expectation(description: "token requested")
      let (responses, sink) = AsyncStream<CalendarToken>.makeStream()
      let request = Task {
        try await sources.accessToken(for: .google) { _ in
          started.fulfill()
          var iterator = responses.makeAsyncIterator()
          guard let value = await iterator.next() else { throw CancellationError() }
          return value
        }
      }
      await fulfillment(of: [started], timeout: 2)
      try sources.select(.apple)
      if disconnect { try await sources.disconnect(.google) } else { try sources.select(.google) }
      sink.yield(
        CalendarToken(accessToken: "renewed", refreshToken: "new", expiresAt: .distantFuture))
      sink.finish()
      do {
        _ = try await request.value
        XCTFail("Stale requester got a token")
      } catch {
        XCTAssertTrue(
          error is CancellationError || error as? CalendarCredentialError == .superseded)
      }
      XCTAssertEqual(try store.read(id)?.refreshToken, disconnect ? nil : "new")
    }
  }
  func testInvalidRefreshCannotOverwriteStoredCredential() async throws {
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let id = UUID()
    defer { try? store.delete(id) }
    let initial = CalendarToken(
      accessToken: "expired", refreshToken: "original", expiresAt: .distantPast)
    try store.write(initial, for: id)
    let credentials = CalendarCredentials(store: store)
    do {
      _ = try await credentials.accessToken(for: id) { _ in
        CalendarToken(accessToken: "", refreshToken: "rotated", expiresAt: .distantFuture)
      }
      XCTFail("Empty token was accepted")
    } catch { XCTAssertEqual((error as? URLError)?.code, .cannotParseResponse) }
    XCTAssertEqual(try store.read(id), initial)
  }

  func testRefreshWithoutReplacementKeepsExistingRefreshToken() async throws {
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let id = UUID()
    defer { try? store.delete(id) }
    try store.write(
      CalendarToken(accessToken: "expired", refreshToken: "original", expiresAt: .distantPast),
      for: id)
    let credentials = CalendarCredentials(store: store)
    let value = try await credentials.accessToken(for: id) { _ in
      CalendarToken(accessToken: "new", expiresAt: .distantFuture)
    }
    XCTAssertEqual(value, "new")
    XCTAssertEqual(try store.read(id)?.refreshToken, "original")
  }

  @MainActor
  func testSwitchingBackPreservesAuthorizationAndResourceSelection() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let token = CalendarToken(accessToken: "google", refreshToken: "r", expiresAt: .distantFuture)
    try await sources.connect(.google, token: token, resourceIDs: ["selected"])
    let google = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(google.id) }
    try sources.select(.apple)
    sources.setEnabled(true)
    let restored = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    XCTAssertEqual(restored.selectedSource, .apple)
    try restored.select(.google)
    XCTAssertEqual(restored.connection(for: .google), google)
    XCTAssertEqual(restored.selectedSource, .google)
    XCTAssertTrue(restored.enabled)
    XCTAssertEqual(try store.read(google.id), token)
    XCTAssertTrue(restored.pendingCleanup.isEmpty)
  }

  @MainActor
  func testDisconnectIsScopedAndPendingCleanupSurvivesRestart() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let failing = FailingDeletionStore()
    let store = failing.keychain
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: failing))
    let token = CalendarToken(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture)
    try await sources.connect(.google, token: token, resourceIDs: ["g"])
    let google = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(google.id) }
    sources.setEnabled(true)
    do {
      try await sources.disconnect(.google)
      XCTFail()
    } catch {
      XCTAssertNil(sources.connection(for: .google))
      XCTAssertEqual(sources.pendingCleanup, [google.id])
    }
    let restarted = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    XCTAssertNil(restarted.selectedSource)
    XCTAssertFalse(restarted.enabled)
    XCTAssertEqual(restarted.pendingCleanup, [google.id])
    try await restarted.retryCleanup()
    XCTAssertNil(try store.read(google.id))
    XCTAssertTrue(restarted.pendingCleanup.isEmpty)
  }

  @MainActor
  func testReauthorizingDifferentAccountRequiresFreshSelection() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    try await sources.connect(
      .google,
      token: CalendarToken(accessToken: "first", refreshToken: "r1", expiresAt: .distantFuture),
      resourceIDs: ["work"])
    let old = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(old.id) }
    try await sources.connect(
      .google,
      token: CalendarToken(accessToken: "next", refreshToken: "r2", expiresAt: .distantFuture),
      resourceIDs: ["school"])
    let current = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(current.id) }
    XCTAssertNotEqual(current.id, old.id)
    XCTAssertEqual(current.resourceIDs, ["school"])
    XCTAssertEqual(try store.read(current.id)?.accessToken, "next")
    XCTAssertNil(try store.read(old.id))
  }

  func testRejectedRefreshRequiresReauthorizationEvenAfterRestart() async throws {
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let id = UUID()
    defer { try? store.delete(id) }
    try store.write(
      CalendarToken(accessToken: "expired", refreshToken: "first", expiresAt: .distantPast), for: id
    )
    let probe = RefreshProbe()
    for _ in 0..<2 {
      do {
        _ = try await CalendarCredentials(store: store).accessToken(for: id) { value in
          _ = try await probe.rotate(value)
          throw CalendarCredentialError.reconnectRequired
        }
        XCTFail("An invalid grant must not return a token")
      } catch { XCTAssertEqual(error as? CalendarCredentialError, .reconnectRequired) }
    }
    let requests = await probe.requests
    XCTAssertEqual(requests, ["first"])
  }

  private actor RefreshProbe {
    private(set) var requests: [String] = []
    func rotate(_ value: String) async throws -> CalendarToken {
      requests.append(value)
      await Task.yield()
      return CalendarToken(accessToken: "new", refreshToken: "rotated", expiresAt: .distantFuture)
    }
  }

  func testConcurrentAccessRefreshesOnceAndPersistsRotation() async throws {
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let id = UUID()
    defer { try? store.delete(id) }
    try store.write(
      CalendarToken(accessToken: "expired", refreshToken: "first", expiresAt: .distantPast), for: id
    )
    let probe = RefreshProbe()
    let credentials = CalendarCredentials(store: store)
    async let first = credentials.accessToken(for: id) { try await probe.rotate($0) }
    async let second = credentials.accessToken(for: id) { try await probe.rotate($0) }
    let tokens = try await [first, second]
    XCTAssertEqual(tokens, ["new", "new"])
    let next = try await CalendarCredentials(store: store).accessToken(for: id) {
      try await probe.rotate($0)
    }
    XCTAssertEqual(next, "new")
    XCTAssertEqual(try store.read(id)?.refreshToken, "rotated")
    let requests = await probe.requests
    XCTAssertEqual(requests, ["first"])
  }

  @MainActor
  func testIsolatedKeychainRestoresTokensOutsideConfiguration() async throws {
    let service = "local.ytiv.tests." + UUID().uuidString
    let store = CalendarKeychain(service: service)
    let token = CalendarToken(
      accessToken: "test-access", refreshToken: "test-refresh", expiresAt: .distantFuture)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let sources = CalendarSources(
      directory: directory, credentials: CalendarCredentials(store: store))
    try await sources.connect(.google, token: token, resourceIDs: ["work"])
    let id = try XCTUnwrap(sources.connection(for: .google)?.id)
    addTeardownBlock { try store.delete(id) }
    let restarted = CalendarKeychain(service: service)
    let restored = CalendarSources(directory: directory)
    let selected = try XCTUnwrap(restored.connection(for: .google))
    XCTAssertEqual(try restarted.read(selected.id), token)
    XCTAssertNil(try restarted.read(UUID()))
    let json = try String(
      contentsOf: directory.appendingPathComponent("calendar-source.json"), encoding: .utf8)
    XCTAssertFalse(json.contains("test-access"))
    XCTAssertFalse(json.contains("test-refresh"))
    try restarted.delete(id)
    XCTAssertNil(try store.read(id))
  }
}

private struct FailingDeletionStore: CalendarSecretStore {
  let keychain = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
  func read(_ id: UUID) throws -> CalendarToken? { try keychain.read(id) }
  func write(_ token: CalendarToken, for id: UUID) throws { try keychain.write(token, for: id) }
  func delete(_ id: UUID) throws { throw CocoaError(.fileWriteNoPermission) }
}
