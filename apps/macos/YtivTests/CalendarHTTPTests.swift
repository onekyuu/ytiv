import XCTest

@testable import Ytiv

private final class RedirectProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    guard let url = request.url, url.host == "graph.microsoft.com" else {
      XCTFail("Unexpected request to a second origin")
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer synthetic")
    let other = URL(string: "https://other.invalid/")!
    let response = HTTPURLResponse(
      url: url, statusCode: 307, httpVersion: nil, headerFields: ["Location": other.absoluteString])!
    client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: other), redirectResponse: response)
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocolDidFinishLoading(self)
  }
}

final class CalendarHTTPTests: XCTestCase {
  func testEveryReadOnlyProviderRouteIsAllowed() throws {
    for (endpoint, path, method) in [
      (CalendarHTTP.Endpoint.google, "/calendar/v3/users/me/calendarList", "GET"),
      (.google, "/calendar/v3/calendars/a%2Fb%40example.com/events", "GET"),
      (.googleToken, "/token", "POST"),
      (.outlook, "/v1.0/me/calendars", "GET"),
      (.outlook, "/v1.0/me/calendars/a%3D/calendarView", "GET"),
      (.microsoftToken, "/common/oauth2/v2.0/token", "POST"),
      (.notion, "/v1/databases/db", "GET"),
      (.notion, "/v1/data_sources/tasks", "GET"),
      (.notion, "/v1/data_sources/tasks/query", "POST"),
    ] {
      XCTAssertTrue(
        endpoint.allows(method: method, url: try CalendarAPI.url(endpoint, path: path)), path)
    }
  }
  func testCalendarWritesAreRejectedBeforeTransport() async throws {
    let http = CalendarHTTP(protocolClass: RedirectProtocol.self)
    for (endpoint, path, method) in [
      (CalendarHTTP.Endpoint.google, "/calendar/v3/calendars/id/events", "POST"),
      (.outlook, "/v1.0/me/calendars/a", "DELETE"), (.notion, "/v1/pages", "POST"),
      (.notion, "/v1/data_sources/tasks/query", "PATCH"), (.googleToken, "/not-a-token", "POST"),
    ] {
      let url = try CalendarAPI.url(endpoint, path: path)
      var request = URLRequest(url: url)
      request.httpMethod = method
      do {
        _ = try await http.send(request, to: endpoint)
        XCTFail("Unexpected network access")
      } catch { XCTAssertEqual((error as? URLError)?.code, .unsupportedURL) }
    }
  }
  func testDefaultTransportIsOfflineInUnitTests() async throws {
    let url = try XCTUnwrap(URL(string: "https://graph.microsoft.com/v1.0/me/calendars"))
    do {
      _ = try await CalendarHTTP().send(URLRequest(url: url), to: .outlook)
      XCTFail()
    } catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet) }
  }

  func testRejectsUntrustedInitialRequest() async throws {
    let http = CalendarHTTP(protocolClass: RedirectProtocol.self)
    for address in [
      "https://other.invalid/", "http://graph.microsoft.com/", "https://graph.microsoft.com:999/",
    ] {
      let url = try XCTUnwrap(URL(string: address))
      do {
        _ = try await http.send(URLRequest(url: url), to: .outlook)
        XCTFail()
      } catch { XCTAssertEqual((error as? URLError)?.code, .badURL) }
    }
  }

  func testRejectsCrossOriginRedirectWithoutContactingDestination() async throws {
    let http = CalendarHTTP(protocolClass: RedirectProtocol.self)
    var request = URLRequest(
      url: try XCTUnwrap(URL(string: "https://graph.microsoft.com/v1.0/me/calendars")))
    request.setValue("Bearer synthetic", forHTTPHeaderField: "Authorization")
    let (_, response) = try await http.send(request, to: .outlook)
    XCTAssertEqual(response.statusCode, 307)
  }
}
