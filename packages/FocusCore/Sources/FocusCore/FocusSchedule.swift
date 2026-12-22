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
  public private(set) var manual: FocusSession?

  public static func manualEnd(start: Date, minutes: Int) -> Date? {
    let end = start.addingTimeInterval(Double(minutes) * 60)
    // Match the year 9999 upper bound of DateTimeOffset and the browser clock.
    guard minutes > 0, end > start, end.timeIntervalSince1970 < 253_402_300_800 else { return nil }
    return end
  }

  public mutating func plan(
    profile: FocusProfile, start: Date, minutes: Int, at now: Date,
    events: [FocusEvent], profiles: [FocusProfile]
  ) -> String? {
    guard manual == nil else { return "已有手动专注或预约。" }
    guard let selected = profiles.first(where: { $0.id == profile.id && $0.isEnabled }) else {
      return "请选择已启用的模式。"
    }
    guard start >= now else { return "请选择未来的开始时间。" }
    guard let end = Self.manualEnd(start: start, minutes: minutes) else {
      return "请输入有效的正整数分钟数。"
    }
    let enabled = profiles.filter(\.isEnabled)
    for item in events
    where !item.isCancelled && !item.isAllDay && item.start < item.end && item.end > now
      && item.start < end
    {
      guard
        Snapshot(
          event: item, profiles: enabled, previous: item.start <= now ? snapshots[item.id] : nil)
          != nil
      else { continue }
      if item.start <= now { return "日历专注进行中，结束后可新建手动专注。" }
      if start < item.end { return "该时段与已有日历专注冲突，请调整开始时间或时长" }
    }
    let event = FocusEvent(
      id: "manual-" + UUID().uuidString, title: "手动专注", notes: "",
      calendarName: "", start: start, end: end, isAllDay: false, isCancelled: false)
    manual = FocusSession(event: event, profile: selected)
    manualNotice = nil
    return nil
  }

  public private(set) var manualStarted = false
  public private(set) var manualNotice: String?

  public mutating func cancelReservation() {
    if !manualStarted { manual = nil }
  }

  public mutating func finishManual() {
    manual = nil
    manualStarted = false
  }

  public mutating func resetCalendar() { snapshots.removeAll() }

  public init() {}

  /// Supply all ongoing and upcoming occurrences in the scheduling horizon.
  /// The order of profiles breaks ties. Event enumeration order is immaterial.
  public mutating func evaluate(
    events: [FocusEvent], profiles: [FocusProfile], at now: Date
  ) -> FocusDecision {
    let enabled = profiles.filter(\.isEnabled)
    if let planned = manual {
      if now >= planned.event.end {
        finishManual()
      } else if !manualStarted {
        if let profile = enabled.first(where: { $0.id == planned.profile.id }) {
          manual = FocusSession(event: planned.event, profile: profile)
        } else {
          manual = nil
          manualNotice = "预约模式已停用或删除，已取消手动专注。"
        }
      }
    }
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
      var next = upcoming.map { $0.event.start }.min()
      if let manual {
        if manual.event.start <= now {
          manualStarted = true
          return FocusDecision(
            current: manual, nextChange: min(manual.event.end, next ?? .distantFuture))
        }
        next = min(manual.event.start, next ?? .distantFuture)
      }
      return FocusDecision(current: nil, nextChange: next)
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
          text.split(whereSeparator: FocusProfile.isTagSeparator)
            .filter { FocusProfile.isTag(String($0)) }.map { $0.lowercased() }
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
