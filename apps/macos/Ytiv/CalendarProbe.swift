import EventKit

enum CalendarProbe: Equatable {
  case found, empty, denied, unavailable, failed

  struct Event {
    let allDay: Bool
    let cancelled: Bool
  }

  @MainActor
  static func run(name: String) async -> Self {
    let store = EKEventStore()
    return await check(
      name: name,
      request: {
        try await store.requestFullAccessToEvents()
      },
      read: { name in
        // An ambiguous name must never broaden the query to all calendars.
        let matches = store.calendars(for: .event).filter { $0.title == name }
        let now = Date()
        guard matches.count == 1, let end = Calendar.current.date(byAdding: .day, value: 7, to: now)
        else { return nil }
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: matches)
        return store.events(matching: predicate).map {
          Event(allDay: $0.isAllDay, cancelled: $0.status == .canceled)
        }
      })
  }

  @MainActor
  static func check(name: String, request: () async throws -> Bool, read: (String) -> [Event]?)
    async -> Self
  {
    do {
      guard try await request() else { return .denied }
    } catch {
      return .failed
    }
    guard let events = read(name) else { return .unavailable }
    return events.contains { !$0.allDay && !$0.cancelled } ? .found : .empty
  }
}
