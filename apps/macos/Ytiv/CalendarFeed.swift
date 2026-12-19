import EventKit
import FocusCore

actor CalendarFeed {
  private lazy var store = EKEventStore()

  func requestFullAccess() async throws -> Bool {
    try await store.requestFullAccessToEvents()
  }

  func calendarNames() async throws -> [String] {
    if CalendarAccess.system == .needsAuthorization {
      guard try await requestFullAccess() else { throw CocoaError(.fileReadNoPermission) }
    }
    guard CalendarAccess.system == .granted else { throw CocoaError(.fileReadNoPermission) }
    return store.calendars(for: .event).map(\.title)
  }

  static func map(_ event: EKEvent) -> FocusEvent? {
    let original =
      event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate ?? event.startDate : nil
    return FocusEvent(event: event, itemID: event.calendarItemIdentifier, occurrence: original)
  }

  func events(at now: Date, calendarName: String? = nil) throws -> [FocusEvent] {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
      throw CocoaError(.fileReadNoPermission)
    }
    var scope: [EKCalendar]?
    if let calendarName {
      let calendars = store.calendars(for: .event).filter { $0.title == calendarName }
      guard calendars.count == 1 else { throw CocoaError(.fileReadNoSuchFile) }
      scope = calendars
    }
    let end = now.addingTimeInterval(7 * 24 * 60 * 60)
    let predicate = store.predicateForEvents(withStart: now, end: end, calendars: scope)
    return store.events(matching: predicate).compactMap(Self.map)
  }
}

extension FocusEvent {
  init?(event: EKEvent, itemID: String, occurrence: Date?) {
    guard let start = event.startDate, let end = event.endDate, let calendar = event.calendar else {
      return nil
    }
    // An occurrence's original date survives edits to a detached instance.
    let id = occurrence.map { itemID + "/" + String($0.timeIntervalSinceReferenceDate) } ?? itemID
    self.init(
      id: id, title: event.title ?? "", notes: event.notes ?? "",
      calendarName: calendar.title, start: start, end: end,
      isAllDay: event.isAllDay, isCancelled: event.status == .canceled)
  }
}
