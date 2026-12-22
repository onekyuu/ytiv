import CryptoKit
import FocusCore
import Foundation

@MainActor
final class ChromeSession {
  var showUnlock: ((String) -> Void)?
  private let monitor: FocusMonitor
  private let instance: String
  private var revision = 0
  private var last: Rules?

  init(monitor: FocusMonitor, instance: String = UUID().uuidString) {
    self.monitor = monitor
    self.instance = instance
  }

  private struct Rules: Equatable {
    let generation: Int
    let profile: FocusProfile
    let end: Date
    let grants: [String: Int64]
  }

  func reply(to data: Data) -> Data? {
    guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let type = fields["type"] as? String
    else { return nil }
    let link: FocusMonitor.BrowserLink
    let count: Int
    if let browser = fields["browser"] {
      guard browser as? String == "edge" else { return nil }
      link = monitor.edge
      count = fields.count - 1
    } else {
      link = monitor.chrome
      count = fields.count
    }
    guard link.enabled else { return nil }
    if type == "ping", count == 1 {
      link.probed = true
      return Data(#"{"type":"pong","client":"Ytiv"}"#.utf8)
    }
    guard (type == "sync" && count == 3) || (type == "unlock" && count == 5) else { return nil }
    struct Request: Decodable {
      let type: String
      let v: Int
      let incognito: Bool?
      let instance: String?
      let revision: Int?
      let host: String?
    }
    guard let request = try? JSONDecoder().decode(Request.self, from: data),
      request.v == 1
    else { return nil }
    let rules = monitor.websiteSession.map {
      Rules(
        generation: monitor.sessionGeneration, profile: $0.profile,
        end: monitor.restrictionEnd($0.event),
        grants: monitor.websiteGrants)
    }
    if rules != last {
      revision += 1
      last = rules
    }
    if request.type == "unlock" {
      guard let host = request.host, FocusProfile.domain(host) == host else { return nil }
      let accepted =
        request.instance == instance && request.revision == revision && rules != nil
        && !monitor.isAllowed(.website(host)) && showUnlock != nil
      if accepted { showUnlock?(host) }
      return try? JSONSerialization.data(withJSONObject: [
        "type": "unlockResult", "v": 1, "accepted": accepted,
      ])
    }
    guard request.type == "sync", let incognito = request.incognito else { return nil }
    monitor.receivedSync(link, incognito: incognito)
    var response: [String: Any] = [
      "type": "clear", "v": 1, "instance": instance, "revision": revision,
    ]
    if let rules {
      response["type"] = "state"
      response["name"] = rules.profile.name
      response["mode"] = rules.profile.websiteMode.rawValue
      response["domains"] = rules.profile.domains
      if rules.profile.websiteMode == .allow, let pages = rules.profile.allowedPages, !pages.isEmpty
      {
        response["pageHashes"] = pages.map { page in
          SHA256.hash(data: Data(page.utf8)).map { String(format: "%02x", $0) }.joined()
        }
      }
      response["endMs"] = Int64(rules.end.timeIntervalSince1970 * 1000)
      response["grants"] = rules.grants
    }
    return try? JSONSerialization.data(withJSONObject: response)
  }
}
