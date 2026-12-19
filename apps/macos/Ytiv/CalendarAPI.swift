import Foundation

enum CalendarAPIError: LocalizedError, Equatable {
  case selectProperties, readPermission, invalidResponse
  case http(Int)
  case missingResource, incomplete

  var errorDescription: String? {
    switch self {
    case .selectProperties: return "所选 Notion 属性已删除或类型改变，请重新选择日期和备注列。"
    case .readPermission: return "请为 Notion 内部连接启用读取内容权限。"
    case .missingResource: return "找不到日历或数据源，请检查 ID 和共享权限。"
    case .invalidResponse: return "日历响应格式异常，请稍后重试。"
    case .incomplete: return "日历数据不完整。若 Notion 查询超限，请选择较小的数据源。"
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
    let (data, response) = try await http.send(request, to: endpoint)
    try Task.checkCancellation()
    switch response.statusCode {
    case 200:
      let decoder = JSONDecoder()
      if endpoint == .notion { decoder.keyDecodingStrategy = .convertFromSnakeCase }
      do { return try decoder.decode(T.self, from: data) } catch {
        throw CalendarAPIError.invalidResponse
      }
    case 403 where endpoint == .notion: throw CalendarAPIError.readPermission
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
