import Foundation

enum CalendarAPIError: LocalizedError, Equatable {
  case invalidResponse, invalidClient
  case http(Int)
  case limited(TimeInterval?)
  case missingResource, incomplete

  static func checkLimit(_ response: HTTPURLResponse, data: Data) throws {
    let code = response.statusCode
    var limited = code == 429
    if code == 403 {
      struct Envelope: Decodable {
        struct Failure: Decodable {
          struct Item: Decodable { let reason: String }
          let errors: [Item]
        }
        let error: Failure
      }
      let reasons = try? JSONDecoder().decode(Envelope.self, from: data).error.errors.map(\.reason)
      limited =
        reasons?.contains(where: { ["rateLimitExceeded", "userRateLimitExceeded"].contains($0) })
        == true
    }
    let header = response.value(forHTTPHeaderField: "Retry-After")
    guard limited || (code >= 500 && header != nil) else { return }
    var seconds: TimeInterval?
    if let header {
      if let delta = Int(header), delta >= 0 {
        seconds = TimeInterval(delta)
      } else {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        seconds = formatter.date(from: header).map { max(0, $0.timeIntervalSinceNow) }
      }
    }
    throw CalendarAPIError.limited(seconds)
  }

  var errorDescription: String? {
    switch self {
    case .invalidClient: return "Google 客户端配置无效，请联系维护者检查此版本的授权配置。"
    case .missingResource: return "找不到日历，请检查 ID 和共享权限。"
    case .invalidResponse: return "日历响应格式异常，请稍后重试。"
    case .incomplete: return "日历数据不完整。请稍后重试。"
    case .limited: return "日历服务暂时限流，请稍后重试。"
    case .http(let code): return "日历请求失败（HTTP \(code)）。"
    }
  }
}

struct CalendarResource: Decodable, Equatable, Identifiable {
  let id: String
  let name: String
}

struct CalendarAPI {
  let http: any CalendarTransport
  let token: String
  var deadline = ContinuousClock.now.advanced(by: .seconds(120))

  static func escaped(_ value: String) -> String {
    value.addingPercentEncoding(
      withAllowedCharacters: CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
  }

  static func url(_ endpoint: CalendarHTTP.Endpoint, path: String, query: [URLQueryItem] = [])
    throws -> URL
  {
    var parts = URLComponents()
    parts.scheme = "https"
    parts.host = endpoint.rawValue
    parts.percentEncodedPath = path
    if !query.isEmpty {
      parts.percentEncodedQueryItems = query.map {
        URLQueryItem(name: escaped($0.name), value: $0.value.map(escaped))
      }
    }
    guard let url = parts.url else { throw URLError(.badURL) }
    return url
  }

  func load<T: Decodable>(_ endpoint: CalendarHTTP.Endpoint, _ request: URLRequest) async throws
    -> T
  {
    try Task.checkCancellation()
    var request = request
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
    // All pages of this resource share a deadline, even when a server keeps sending bytes.
    let (data, response) = try await withThrowingTaskGroup(of: (Data, HTTPURLResponse).self) {
      group in
      group.addTask { [request] in try await http.send(request, to: endpoint) }
      group.addTask {
        try await Task.sleep(until: deadline, clock: .continuous)
        throw URLError(.timedOut)
      }
      defer { group.cancelAll() }
      guard let result = try await group.next() else { throw CancellationError() }
      return result
    }
    try Task.checkCancellation()
    try CalendarAPIError.checkLimit(response, data: data)
    switch response.statusCode {
    case 200:
      let decoder = JSONDecoder()
      do { return try decoder.decode(T.self, from: data) } catch {
        throw CalendarAPIError.invalidResponse
      }
    case 404: throw CalendarAPIError.missingResource
    case 401: throw CalendarCredentialError.reconnectRequired
    default: throw CalendarAPIError.http(response.statusCode)
    }
  }
}

// A malformed event is local to one row. The page and its continuation must still decode strictly.
struct CalendarRecord<Value: Decodable>: Decodable {
  let value: Value?
  init(from decoder: Decoder) throws {
    value = try? Value(from: decoder)
  }
}
