import Foundation

protocol CalendarTransport: Sendable {
  func send(_ request: URLRequest, to endpoint: CalendarHTTP.Endpoint) async throws -> (
    Data, HTTPURLResponse
  )
}

final class CalendarHTTP: CalendarTransport {
  enum Endpoint: String {
    case google = "www.googleapis.com"
    case outlook = "graph.microsoft.com"
    case notion = "api.notion.com"
    case googleToken = "oauth2.googleapis.com"
    case microsoftToken = "login.microsoftonline.com"
  }

  private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }

  private let session: URLSession
  private let offline: Bool

  init(protocolClass: URLProtocol.Type? = nil) {
    #if DEBUG
      offline =
        protocolClass == nil
        && (NSClassFromString("XCTestCase") != nil
          || ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] != nil)
    #else
      offline = false
    #endif
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 120
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    if let protocolClass { configuration.protocolClasses = [protocolClass] }
    session = URLSession(
      configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
  }

  deinit { session.invalidateAndCancel() }

  func send(_ request: URLRequest, to endpoint: Endpoint) async throws -> (Data, HTTPURLResponse) {
    guard !offline else { throw URLError(.notConnectedToInternet) }
    guard let url = request.url, url.scheme == "https", url.host == endpoint.rawValue,
      url.port == nil || url.port == 443, url.user == nil, url.password == nil,
      request.value(forHTTPHeaderField: "Host") == nil
    else { throw URLError(.badURL) }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (data, http)
  }
}
