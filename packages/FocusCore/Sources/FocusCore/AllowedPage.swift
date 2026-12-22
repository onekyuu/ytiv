import Foundation

extension FocusProfile {
  public static func allowedPage(_ input: String) -> String? {
    guard !input.contains(where: { $0.isWhitespace || $0 == "\\" }),
      let url = URLComponents(string: input), let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http", url.user == nil, url.password == nil,
      let host = url.host.flatMap(domain), (0...65535).contains(url.port ?? 0)
    else { return nil }
    let port = url.port == (scheme == "https" ? 443 : 80) ? nil : url.port
    var path = url.percentEncodedPath
    if path.isEmpty { path = "/" }
    if path.count > 1 && path.hasSuffix("/") { path.removeLast() }
    if port == nil, ["bilibili.com", "www.bilibili.com", "m.bilibili.com"].contains(host),
      path.range(of: #"^/video/BV[A-Za-z0-9]+$"#, options: .regularExpression) != nil
    {
      return "https://www.bilibili.com" + path
    }
    if port == nil {
      let video: String?
      if ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(host), path == "/watch" {
        let ids = (url.queryItems ?? []).filter { $0.name == "v" }
        guard ids.count == 1, let id = ids.first?.value else { return nil }
        video = id
      } else {
        video = host == "youtu.be" && path != "/" ? String(path.dropFirst()) : nil
      }
      if let video {
        guard video.range(of: #"^[A-Za-z0-9_-]+\z"#, options: .regularExpression) != nil else {
          return nil
        }
        return "https://www.youtube.com/watch?v=" + video
      }
    }
    let query = (url.percentEncodedQuery ?? "").split(separator: "&").filter { item in
      let key = item.prefix { $0 != "=" }.lowercased()
      return !key.hasPrefix("utm_") && !["trackid", "spm_id_from", "fbclid", "gclid"].contains(key)
    }.joined(separator: "&")
    let origin = scheme + "://" + host + (port.map { ":\($0)" } ?? "")
    return origin + path + (query.isEmpty ? "" : "?" + query)
  }
}
