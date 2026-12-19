import FocusCore
import Foundation

struct OutlookCalendar {
  let api: CalendarAPI

  private struct Page<Value: Decodable>: Decodable {
    let value: [Value]
    let next: String?
    enum CodingKeys: String, CodingKey {
      case value
      case next = "@odata.nextLink"
    }
  }

  func calendars() async throws -> [CalendarResource] {
    try await list(CalendarAPI.url(.outlook, path: "/v1.0/me/calendars"))
  }

  private func list<Entry: Decodable>(_ initial: URL) async throws -> [Entry] {
    var url = initial
    var resources: [Entry] = []
    var visited = Set<URL>()
    while visited.insert(url).inserted {
      var request = URLRequest(url: url)
      request.setValue(
        #"outlook.timezone="UTC", IdType="ImmutableId""#, forHTTPHeaderField: "Prefer")
      let page: Page<Entry> = try await api.load(.outlook, request)
      resources += page.value
      guard let link = page.next else { return resources }
      guard let next = URL(string: link), next.scheme == "https",
        next.host == CalendarHTTP.Endpoint.outlook.rawValue, next.port == nil || next.port == 443,
        next.user == nil, next.password == nil, next.fragment == nil
      else {
        throw CalendarAPIError.invalidResponse
      }
      url = next
    }
    throw CalendarAPIError.incomplete
  }

  private struct Event: Decodable {
    struct Time: Decodable {
      let dateTime: String
      let timeZone: String
      var instant: Date? {
        guard timeZone == "UTC" else { return nil }
        return CalendarEventValues.timestamp(dateTime.hasSuffix("Z") ? dateTime : dateTime + "Z")
      }
    }
    let id: String
    struct Body: Decodable {
      let contentType: String?
      let content: String?
      var text: String {
        guard let content else { return "" }
        switch contentType?.lowercased() {
        case "html": return CalendarEventValues.visibleText(content)
        case "text": return content
        default: return ""
        }
      }
    }
    let subject: String?
    let body: Body?
    let type: String?
    let isAllDay: Bool?
    let isCancelled: Bool?
    let seriesMasterId: String?
    let originalStart: String?
    let start: Time
    let end: Time
  }

  func events(in resource: CalendarResource, connectionID: UUID, window: CalendarWindow)
    async throws -> [FocusEvent]
  {
    let url = try CalendarAPI.url(
      .outlook, path: "/v1.0/me/calendars/" + CalendarAPI.escaped(resource.id) + "/calendarView",
      query: [
        .init(name: "startDateTime", value: window.start.ISO8601Format()),
        .init(name: "endDateTime", value: window.end.ISO8601Format()),
      ])
    let records: [CalendarRecord<Event>] = try await list(url)
    let events = records.compactMap { item -> FocusEvent? in
      guard let event = item.value, event.type != "seriesMaster",
        event.isAllDay != true, event.isCancelled != true,
        (event.type != "exception" && event.type != "occurrence") || event.seriesMasterId != nil,
        let key = CalendarEventValues.occurrenceID(
          id: event.id, series: event.seriesMasterId,
          original: event.originalStart.flatMap(CalendarEventValues.timestamp)),
        let start = event.start.instant, let end = event.end.instant
      else { return nil }
      return FocusEvent(
        id: key, title: event.subject ?? "", notes: event.body?.text ?? "",
        calendarName: resource.name, start: start, end: end, isAllDay: false, isCancelled: false)
    }
    return window.events(events, connectionID: connectionID, resourceID: resource.id)
  }
}
