import Foundation

public enum ListMode: String, Codable, CaseIterable, Sendable {
  case unrestricted, allow, block

  fileprivate func permits(listed: Bool) -> Bool {
    switch self {
    case .unrestricted: return true
    case .allow: return listed
    case .block: return !listed
    }
  }
}

public struct FocusSettings: Equatable, Codable, Sendable {
  public var temporaryAccessMinutes = 3
  public var profiles: [FocusProfile] = []
  public init() {}

  func validate() throws {
    guard temporaryAccessMinutes > 0, Set(profiles.map(\.id)).count == profiles.count,
      profiles.allSatisfy({ $0.validationIssue == nil })
    else { throw CocoaError(.fileReadCorruptFile) }
  }
}

public struct FocusProfile: Identifiable, Equatable, Codable, Sendable {
  public private(set) var id = UUID()
  public var isEnabled = true
  public var appIDs: [String] = []
  public var domains: [String] = []
  public var applicationMode: ListMode = .unrestricted
  public var websiteMode: ListMode = .unrestricted
  public var name: String
  public var tags: [String] = []
  public var calendars: [String] = []

  public init(name: String) { self.name = name }

  public var validationIssue: String? {
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写模式名称。" }
    if !tags.allSatisfy({
      $0.hasPrefix("#") && $0.count > 1
        && !$0.dropFirst().contains(where: { $0 == "#" || $0.isWhitespace })
    }) {
      return "标签须以 # 开头，且不能包含空格或多个 #。"
    }
    if !domains.allSatisfy({ Self.domain($0) == $0 }) {
      return "请输入完整域名，例如 youtube.com，不含协议或路径。"
    }
    for items in [appIDs, calendars, domains, tags.map({ $0.lowercased() })] {
      if Set(items).count != items.count
        || items.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
      {
        return "列表中存在重复项或空白项。"
      }
    }
    return nil
  }

  public static func domain(_ input: String) -> String? {
    let host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard host.utf8.count <= 253, labels.count >= 2,
      labels.allSatisfy({ label in
        (1...63).contains(label.count) && label.first != "-" && label.last != "-"
          && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
      })
    else { return nil }
    return host
  }

  public func duplicate() -> Self {
    var copy = self
    copy.id = UUID()
    copy.name += " 副本"
    copy.isEnabled = false
    return copy
  }

  public func permits(appID: String, host: String? = nil) -> Bool {
    guard applicationMode.permits(listed: appIDs.contains(appID)) else { return false }
    guard let host else { return true }
    return permitsWebsite(host)
  }

  public func permitsWebsite(_ host: String) -> Bool {
    let normalized = (host.hasSuffix(".") ? String(host.dropLast()) : host).lowercased()
    return websiteMode.permits(
      listed: domains.contains {
        normalized == $0 || normalized.hasSuffix("." + $0)
      })
  }
}
