import FocusCore
import Foundation

struct ProfileFields {
  var profile: FocusProfile
  var tagText: String
  var domainText: String
  var pageText: String

  init(profile: FocusProfile) {
    self.profile = profile
    tagText = profile.tags.joined(separator: " ")
    domainText = profile.domains.joined(separator: "，")
    pageText = (profile.allowedPages ?? []).joined(separator: "\n")
  }

  var value: FocusProfile {
    var edited = profile
    edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
    edited.tags = entries(tagText)
    edited.domains = entries(domainText).map { FocusProfile.domain($0) ?? $0 }
    if edited.websiteMode == .allow {
      let pages = pageText.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .map { FocusProfile.allowedPage($0) ?? $0 }
      edited.allowedPages = pages.isEmpty ? nil : pages
    }
    return edited
  }

  private func entries(_ text: String) -> [String] {
    text.split { ",，、".contains($0) || $0.isWhitespace }.map(String.init)
  }

  mutating func addApplications(_ urls: [URL]) -> [String] {
    var rejected: [String] = []
    for url in urls {
      guard let id = Bundle(url: url)?.bundleIdentifier, !id.isEmpty else {
        rejected.append(url.lastPathComponent)
        continue
      }
      if !profile.appIDs.contains(id) { profile.appIDs.append(id) }
    }
    return rejected
  }
}
