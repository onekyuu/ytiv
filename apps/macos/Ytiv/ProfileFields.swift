import FocusCore
import Foundation

struct ProfileFields {
  var profile: FocusProfile
  // Only newly typed names use delimiters. A selected calendar may itself contain commas.
  var calendarNames = ""
  var tagText: String
  var domainText: String

  init(profile: FocusProfile) {
    self.profile = profile
    tagText = profile.tags.joined(separator: " ")
    domainText = profile.domains.joined(separator: "，")
  }

  mutating func applyTypedCalendarNames() {
    profile.calendars = combinedCalendars
    calendarNames = ""
  }

  private var combinedCalendars: [String] {
    var names = profile.calendars
    for name in entries(calendarNames, splitSpaces: false) where !names.contains(name) {
      names.append(name)
    }
    return names
  }

  var value: FocusProfile {
    var edited = profile
    edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
    edited.calendars = combinedCalendars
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
