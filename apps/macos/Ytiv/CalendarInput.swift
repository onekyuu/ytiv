import FocusCore
import Foundation
import Observation

@MainActor
@Observable final class CalendarInput {
  let sources: CalendarSources
  let cloud: CloudCalendarFeed
  let apple = CalendarFeed()

  init(sources: CalendarSources, cloud: CloudCalendarFeed) {
    self.sources = sources
    self.cloud = cloud
  }

  private(set) var issue: String?

  var access: CalendarAccess {
    guard sources.enabled, let source = sources.selectedSource else { return .disabled }
    if source == .apple { return .system }
    return sources.connection(for: source) == nil ? .disabled : .granted
  }

  func names() async throws -> [String] {
    guard let source = sources.selectedSource else { return [] }
    if source == .apple { return try await apple.calendarNames() }
    let names = try await cloud.resourceNames(for: source)
    return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  func events(at now: Date) async throws -> [FocusEvent] {
    guard sources.enabled, let source = sources.selectedSource else { return [] }
    let revision = sources.revision
    do {
      let result: [FocusEvent]
      if source == .apple {
        result = try await apple.events(at: now)
      } else {
        result = try await cloud.events(at: now)
      }
      try Task.checkCancellation()
      guard revision == sources.revision else { throw CalendarCredentialError.superseded }
      issue = source == .apple ? nil : cloud.resourceWarning
      return result
    } catch {
      if !Task.isCancelled && revision == sources.revision && sources.selectedSource == source {
        issue =
          (error as? CalendarAPIError)?.errorDescription
          ?? (error as? CalendarCredentialError)?.errorDescription
          ?? "日历读取失败，请检查连接。"
      }
      throw error
    }
  }

  func reset() { issue = nil }
}
