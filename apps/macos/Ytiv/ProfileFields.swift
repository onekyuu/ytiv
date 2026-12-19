import FocusCore
import Foundation

struct ProfileFields {
  var profile: FocusProfile
  var calendarNames: String
  var tagText: String
  var domainText: String

  init(profile: FocusProfile) {
    self.profile = profile
    calendarNames = profile.calendars.joined(separator: "，")
    tagText = profile.tags.joined(separator: " ")
    domainText = profile.domains.joined(separator: "，")
  }

  var value: FocusProfile {
    var edited = profile
    edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
    edited.calendars = entries(calendarNames, splitSpaces: false)
    edited.tags = entries(tagText, splitSpaces: true)
    edited.domains = entries(domainText, splitSpaces: true).map { FocusProfile.domain($0) ?? $0 }
    return edited
  }

  private func entries(_ text: String, splitSpaces: Bool) -> [String] {
    text.split { ",，、".contains($0) || $0.isNewline || (splitSpaces && $0.isWhitespace) }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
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
