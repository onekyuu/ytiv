import Foundation

/// The caller supplies a stable ID for each occurrence, including repeated events.
public struct FocusEvent: Sendable, Identifiable {
  public let id: String
  public var title: String
  public var notes: String
  public var calendarName: String
  public var start: Date
  public var end: Date
  public var isAllDay: Bool
  public var isCancelled: Bool

  public init(
    id: String, title: String, notes: String, calendarName: String, start: Date, end: Date,
    isAllDay: Bool, isCancelled: Bool
  ) {
    self.id = id
    self.title = title
    self.notes = notes
    self.calendarName = calendarName
    self.start = start
    self.end = end
    self.isAllDay = isAllDay
    self.isCancelled = isCancelled
  }
}

public struct FocusSession: Sendable {
  public let event: FocusEvent
  public let profile: FocusProfile
}

public struct FocusDecision: Sendable {
  public let current: FocusSession?
  /// First known change of occurrence, including a return to idle.
  public let nextChange: Date?
}

/// Keep one schedule for successive evaluations. Snapshots last only while
/// the corresponding occurrence is still present and in progress.
public struct FocusSchedule: Sendable {
  private var snapshots: [String: Snapshot] = [:]

  public init() {}

  /// Supply all ongoing and upcoming occurrences in the scheduling horizon.
  /// The order of profiles breaks ties. Event enumeration order is immaterial.
  public mutating func evaluate(
    events: [FocusEvent], profiles: [FocusProfile], at now: Date
  ) -> FocusDecision {
    let enabled = profiles.filter(\.isEnabled)
    var retained: [String: Snapshot] = [:]
    var current: Candidate?
    var upcoming: [Candidate] = []

    for event in events {
      guard !event.isAllDay, !event.isCancelled, event.start < event.end, now < event.end else {
        continue
      }
      let started = event.start <= now
      let previous = started ? snapshots[event.id] : nil
      guard let match = Snapshot(event: event, profiles: enabled, previous: previous) else {
        continue
      }
      let candidate = Candidate(event: event, match: match)
      guard started else {
        upcoming.append(candidate)
        continue
      }
      // A higher-priority event can temporarily cover an existing session.
      if previous != nil { retained[event.id] = match }
      if current.map({ candidate.precedes($0) }) ?? true { current = candidate }
    }

    snapshots = retained
    guard let current else {
      return FocusDecision(current: nil, nextChange: upcoming.map { $0.event.start }.min())
    }
    snapshots[current.event.id] = current.match
    var next = current.event.end
    for candidate in upcoming where candidate.precedes(current) {
      next = min(next, candidate.event.start)
    }
    let session = FocusSession(event: current.event, profile: current.match.profile)
    return FocusDecision(current: session, nextChange: next)
  }

  private struct Snapshot: Sendable {
    let tags: Set<String>
    let calendar: String
    let profile: FocusProfile
    let tagged: Bool
    let order: Int

    init?(event: FocusEvent, profiles: [FocusProfile], previous: Self?) {
      let tags = Set(
        [event.title, event.notes].flatMap { text in
          text.split { $0.isWhitespace || "，、。；：！？（）【】「」『』,;!?()[]".contains($0) }
            .filter { $0.hasPrefix("#") }.map { $0.lowercased() }
        })
      // A time edit keeps the selected rules. Retagging can select another mode.
      if let previous, previous.tags == tags, previous.calendar == event.calendarName {
        self = previous
        return
      }
      let tagIndex = profiles.firstIndex { $0.tags.contains { tags.contains($0.lowercased()) } }
      guard
        let index = tagIndex
          ?? profiles.firstIndex(where: { $0.calendars.contains(event.calendarName) })
      else { return nil }
      self.tags = tags
      calendar = event.calendarName
      tagged = tagIndex != nil
      order = index
      if let previous, previous.profile.id == profiles[index].id {
        profile = previous.profile
      } else {
        profile = profiles[index]
      }
    }
  }

  private struct Candidate {
    let event: FocusEvent
    let match: Snapshot

    func precedes(_ other: Self) -> Bool {
      if match.tagged != other.match.tagged { return match.tagged }
      if event.start != other.event.start { return event.start > other.event.start }
      if match.order != other.match.order { return match.order < other.match.order }
      // Keep the same occurrence when the calendar provider changes enumeration order.
      return event.id < other.event.id
    }
  }
}
