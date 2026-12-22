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

  func validate(previous: FocusSettings? = nil) throws {
    guard temporaryAccessMinutes > 0, Set(profiles.map(\.id)).count == profiles.count else {
      throw CocoaError(.fileReadCorruptFile)
    }
    for profile in profiles {
      // 允许读取或原样保留旧标签，新增或修改的标签使用当前分词规则。
      let unchanged = previous == nil || previous?.profiles.first { $0.id == profile.id }?.tags == profile.tags
      if profile.validationIssue(allowLegacyTags: unchanged) != nil {
        throw CocoaError(.fileReadCorruptFile)
      }
    }
  }
}

public struct FocusProfile: Identifiable, Equatable, Codable, Sendable {
  public private(set) var id = UUID()
  public var isEnabled = true
  public var appIDs: [String] = []
  public var domains: [String] = []
  public var allowedPages: [String]?
  public var applicationMode: ListMode = .unrestricted
  public var websiteMode: ListMode = .unrestricted
  public var name: String
  public var tags: [String] = []
  public var calendars: [String] = []

  public init(name: String) { self.name = name }

  static func isTagSeparator(_ character: Character) -> Bool {
    character.isWhitespace || "，、。；：！？（）【】「」『』,;!?()[]".contains(character)
  }

  static func isTag(_ tag: String, allowLegacy: Bool = false) -> Bool {
    tag.hasPrefix("#") && tag.count > 1
      && !tag.dropFirst().contains { $0 == "#" || (allowLegacy ? $0.isWhitespace : isTagSeparator($0)) }
  }

  public var validationIssue: String? { validationIssue(allowLegacyTags: false) }

  fileprivate func validationIssue(allowLegacyTags: Bool) -> String? {
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请填写模式名称。" }
    if !tags.allSatisfy({ Self.isTag($0, allowLegacy: allowLegacyTags) }) {
      return "标签须以 # 开头，且不能包含空格、分隔标点或多个 #。"
    }
    if !domains.allSatisfy({ Self.domain($0) == $0 }) {
      return "请输入完整域名，例如 youtube.com，不含协议或路径。"
    }
    if let allowedPages, !allowedPages.allSatisfy({ Self.allowedPage($0) == $0 }) {
      return "允许的页面请每行填写一个有效的 HTTP 或 HTTPS 网址，不含登录凭据。"
    }
    for items in [appIDs, calendars, domains, allowedPages ?? [], tags.map({ $0.lowercased() })] {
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
