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
