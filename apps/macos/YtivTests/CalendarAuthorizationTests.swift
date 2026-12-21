import XCTest

@testable import Ytiv

@MainActor
private final class TestBrowser: AuthorizationBrowser {
  var result: (String) -> String? = { "state=" + $0 + "&code=ok" }
  var callback: ((Result<URL, Error>) -> Void)?
  var states: [String] = []
  var stopped = 0
  let redirect = URL(string: "http://127.0.0.1:35678/")!

  func start(
    host: String, ready: @escaping (URL) -> Void, callback: @escaping (Result<URL, Error>) -> Void
  ) throws {
    self.callback = callback
    ready(redirect)
  }

  func open(_ url: URL) -> Bool {
    guard
      let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(
        where: { $0.name == "state" })?.value
    else { return false }
    states.append(state)
    if let query = result(state), let reply = URL(string: redirect.absoluteString + "?" + query) {
      callback?(.success(reply))
      callback?(.success(reply))
    }
    return true
  }

  func stop() {
    stopped += 1
    callback = nil
  }
}

@MainActor
final class CalendarAuthorizationTests: XCTestCase {
  func testTaskCancellationReleasesBrowserWithoutExchanging() async throws {
    let browser = TestBrowser()
    let started = expectation(description: "Browser opened")
    browser.result = { _ in
      started.fulfill()
      return nil
    }
    let session = CalendarAuthorization()
    let request = Task {
      try await session.connect(
        browser: browser, timeout: .seconds(5),
        authorizationURL: { _, state, _ in
          try XCTUnwrap(URL(string: "https://example.invalid/?state=" + state))
        }, exchange: { _ in XCTFail("Cancelled request exchanged a code") })
    }
    await fulfillment(of: [started], timeout: 2)
    request.cancel()
    do {
      try await request.value
      XCTFail()
    } catch { XCTAssertTrue(error is CancellationError) }
    XCTAssertEqual(browser.stopped, 1)
    XCTAssertNil(browser.callback)
  }

  func testDesktopClientConfiguration() throws {
    let value = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "YtivGoogleClientID") as? String)
    XCTAssertFalse(value.hasPrefix("$("))
    let secret = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "YtivGoogleClientSecret") as? String)
    XCTAssertFalse(secret.hasPrefix("$("))
    XCTAssertEqual(CalendarOAuth.configuredClient?.id, value.isEmpty || secret.isEmpty ? nil : value)
    if let client = CalendarOAuth.configuredClient {
      XCTAssertTrue(client.secret == secret)
    }
  }

  func testLoopbackCallbackClosesListenerBeforeExchange() async throws {
    let session = CalendarAuthorization()
    let local = URLSession(configuration: .ephemeral)
    defer { local.invalidateAndCancel() }
    var reply: URL?
    let browser = LoopbackBrowser { _ in
      guard let reply else { return false }
      local.dataTask(with: reply).resume()
      return true
    }
    let code = try await session.connect(
      browser: browser, timeout: .seconds(5),
      authorizationURL: { redirect, state, _ in
        XCTAssertEqual(redirect.host, "127.0.0.1")
        reply = redirect.appending(queryItems: [
          .init(name: "state", value: state), .init(name: "code", value: "only-once"),
        ])
        return try XCTUnwrap(URL(string: "https://example.invalid/"))
      }, exchange: { $0.code })
    XCTAssertEqual(code, "only-once")
    let address = try XCTUnwrap(reply)
    do {
      _ = try await local.data(from: address)
      XCTFail("Listener remained open")
    } catch { XCTAssertTrue(error is URLError) }
  }

  func testFailedSessionsNeverExchangeAndAllowRetry() async throws {
    let session = CalendarAuthorization()
    let browser = TestBrowser()
    var exchanges = 0
    func connect(_ timeout: Duration = .seconds(1)) async throws -> String {
      try await session.connect(
        browser: browser, timeout: timeout,
        authorizationURL: { _, state, _ in
          try XCTUnwrap(URL(string: "https://example.invalid/?state=" + state))
        },
        exchange: { grant in
          exchanges += 1
          XCTAssertEqual(grant.redirect, browser.redirect)
          XCTAssertGreaterThanOrEqual(grant.verifier.count, 43)
          return grant.code
        })
    }

    browser.result = { _ in "state=wrong&code=bad" }
    do {
      _ = try await connect()
      XCTFail()
    } catch { XCTAssertEqual(error as? AuthorizationFailure, .invalidCallback) }
    browser.result = { "state=" + $0 + "&error=access_denied" }
    do {
      _ = try await connect()
      XCTFail()
    } catch { XCTAssertTrue(error is CancellationError) }
    browser.result = { _ in nil }
    do {
      _ = try await connect(.milliseconds(10))
      XCTFail()
    } catch { XCTAssertEqual(error as? AuthorizationFailure, .timedOut) }
    XCTAssertEqual(exchanges, 0)
    XCTAssertEqual(browser.stopped, 3)
    browser.result = { "state=" + $0 + "&code=ok" }
    let value = try await connect()
    XCTAssertEqual(value, "ok")
    XCTAssertEqual(exchanges, 1)
    XCTAssertEqual(Set(browser.states).count, 4)
    XCTAssertNil(browser.callback)
  }
}
