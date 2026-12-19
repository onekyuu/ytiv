import FocusCore
import Foundation

struct CalendarWindow {
  let start: Date
  var end: Date { start.addingTimeInterval(7 * 24 * 60 * 60) }

  func events(_ events: [FocusEvent], connectionID: UUID, resourceID: String) -> [FocusEvent] {
    var seen = Set<String>()
    // Length-prefix the resource so separators in opaque provider IDs cannot collide.
    let prefix = connectionID.uuidString + ":" + String(resourceID.utf8.count) + ":" + resourceID
    return events.compactMap { event in
      guard event.start < event.end, event.start < end, event.end > start,
        !event.id.isEmpty, !event.isCancelled, !event.isAllDay, seen.insert(event.id).inserted
      else { return nil }
      return FocusEvent(
        id: prefix + event.id, title: event.title, notes: event.notes,
        calendarName: event.calendarName, start: event.start, end: event.end,
        isAllDay: false, isCancelled: false)
    }
  }
}
