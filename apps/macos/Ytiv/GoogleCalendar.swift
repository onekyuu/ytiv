import FocusCore
import Foundation

struct GoogleCalendar {
  let api: CalendarAPI

  private struct DirectoryEntry: Decodable {
    let id: String
    let summary: String
    let summaryOverride: String?
  }

  private struct Page<Entry: Decodable>: Decodable {
    let items: [Entry]
    let nextPageToken: String?
  }

  private func list<Entry: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> [Entry]
  {
    var items: [Entry] = []
    var seen = Set<String>()
    var parameters = query
    while true {
      let url = try CalendarAPI.url(.google, path: "/calendar/v3/" + path, query: parameters)
      let page: Page<Entry> = try await api.load(.google, URLRequest(url: url))
      items += page.items
      guard let token = page.nextPageToken else { return items }
      guard !token.isEmpty, seen.insert(token).inserted else { throw CalendarAPIError.incomplete }
      parameters = query + [.init(name: "pageToken", value: token)]
    }
  }

  func calendars() async throws -> [CalendarResource] {
    let entries: [DirectoryEntry] = try await list(
      "users/me/calendarList", query: [.init(name: "minAccessRole", value: "reader")])
    return entries.map { CalendarResource(id: $0.id, name: $0.summaryOverride ?? $0.summary) }
  }

  private struct Event: Decodable {
    struct Time: Decodable {
      let dateTime: String?
      let timeZone: String?
      var instant: Date? {
        guard let dateTime else { return nil }
        if let explicit = CalendarEventValues.timestamp(dateTime) { return explicit }
        guard let timeZone else { return nil }
        return CalendarEventValues.localTimestamp(dateTime, zone: timeZone)
      }
    }
    let id: String
    let summary: String?
    let description: String?
    let recurringEventId: String?
    let originalStartTime: Time?
    let status: String?
    let endTimeUnspecified: Bool?
    let start: Time?
    let end: Time?
  }

  func events(in resource: CalendarResource, connectionID: UUID, window: CalendarWindow)
    async throws -> [FocusEvent]
  {
    let path = "calendars/" + CalendarAPI.escaped(resource.id) + "/events"
    let records: [CalendarRecord<Event>] = try await list(
      path,
      query: [
        .init(name: "singleEvents", value: "true"), .init(name: "showDeleted", value: "false"),
        .init(name: "timeZone", value: "UTC"),
        .init(name: "timeMin", value: window.start.ISO8601Format()),
        .init(name: "timeMax", value: window.end.ISO8601Format()),
      ])
    let events = records.compactMap { record -> FocusEvent? in
      guard let event = record.value, event.status != "cancelled", event.endTimeUnspecified != true,
        let key = CalendarEventValues.occurrenceID(
          id: event.id, series: event.recurringEventId, original: event.originalStartTime?.instant),
        let start = event.start?.instant, let end = event.end?.instant
      else { return nil }
      return FocusEvent(
        id: key, title: event.summary ?? "",
        notes: CalendarEventValues.visibleText(event.description ?? ""),
        calendarName: resource.name, start: start, end: end, isAllDay: false, isCancelled: false)
    }
    return window.events(events, connectionID: connectionID, resourceID: resource.id)
  }
}
