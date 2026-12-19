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

    func allows(method: String?, url: URL) -> Bool {
      let path = url.path(percentEncoded: true)
      let parts = path.split(separator: "/")
      guard !parts.contains("."), !parts.contains("..") else { return false }
      switch self {
      case .googleToken: return method == "POST" && path == "/token"
      case .microsoftToken: return method == "POST" && path == "/common/oauth2/v2.0/token"
      case .google:
        return method == "GET"
          && (path == "/calendar/v3/users/me/calendarList"
            || (parts.count == 5 && path.hasPrefix("/calendar/v3/calendars/")
              && parts.last == "events"))
      case .outlook:
        return method == "GET"
          && (path == "/v1.0/me/calendars"
            || (parts.count == 5 && path.hasPrefix("/v1.0/me/calendars/")
              && parts.last == "calendarView"))
      case .notion:
        guard parts.first == "v1", parts.count >= 3 else { return false }
        if method == "GET" {
          return parts.count == 3 && ["databases", "data_sources"].contains(parts[1])
        }
        return method == "POST" && parts.count == 4 && parts[1] == "data_sources"
          && parts.last == "query"
      }
    }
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
    guard endpoint.allows(method: request.httpMethod, url: url) else {
      throw URLError(.unsupportedURL)
    }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (data, http)
  }
}
