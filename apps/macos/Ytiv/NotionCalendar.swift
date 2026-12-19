import FocusCore
import Foundation

struct NotionCalendar {
  let api: CalendarAPI
  struct Schema {
    let name: String
    let titleID: String
    let dates: [CalendarResource]
    let notes: [CalendarResource]

    func validate(dateID: String?, notesID: String?) throws {
      guard dates.contains(where: { $0.id == dateID }) else {
        throw CalendarAPIError.selectProperties
      }
      if let notesID, !notes.contains(where: { $0.id == notesID }) {
        throw CalendarAPIError.selectProperties
      }
    }
  }

  private struct Database: Decodable {
    let dataSources: [CalendarResource]
  }

  private struct RichText: Decodable {
    let plainText: String
  }

  private struct Source: Decodable {
    struct Property: Decodable {
      let id: String
      let type: String
    }
    let title: [RichText]
    let properties: [String: Property]
  }

  private func request(_ path: String, properties: [String] = []) throws -> URLRequest {
    let url = try CalendarAPI.url(
      .notion, path: "/v1/" + path,
      query: properties.map { URLQueryItem(name: "filter_properties", value: $0) })
    var request = URLRequest(url: url)
    request.setValue("2026-12-01", forHTTPHeaderField: "Notion-Version")
    return request
  }

  func dataSources(databaseID: String) async throws -> [CalendarResource] {
    let database: Database = try await api.load(
      .notion, request("databases/" + CalendarAPI.escaped(databaseID)))
    return database.dataSources
  }

  func schema(for id: String) async throws -> Schema {
    let source: Source = try await api.load(
      .notion, request("data_sources/" + CalendarAPI.escaped(id)))
    func fields(ofType type: String) -> [CalendarResource] {
      source.properties.compactMap { name, property in
        property.type == type ? CalendarResource(id: property.id, name: name) : nil
      }.sorted { $0.name < $1.name }
    }
    guard let title = fields(ofType: "title").first else { throw CalendarAPIError.invalidResponse }
    return Schema(
      name: source.title.map(\.plainText).joined(), titleID: title.id,
      dates: fields(ofType: "date"), notes: fields(ofType: "rich_text"))
  }

  private struct DateRange: Decodable {
    let start: String
    let end: String?
    let timeZone: String?
    func parse(_ value: String) -> Date? {
      guard let zone = timeZone else { return CalendarEventValues.timestamp(value) }
      return CalendarEventValues.localTimestamp(value, zone: zone)
    }
  }

  private struct Row: Decodable {
    struct Property: Decodable {
      let id: String
      let type: String
      let title: [RichText]?
      let richText: [RichText]?
      let date: DateRange?
    }
    let id: String
    let object: String
    let inTrash: Bool
    let properties: [String: Property]
  }

  private struct Page: Decodable {
    let results: [CalendarRecord<Row>]
    struct Status: Decodable { let type: String }
    let requestStatus: Status?
    let hasMore: Bool
    let nextCursor: String?
  }

  func events(connection: CalendarConnection, window: CalendarWindow) async throws -> [FocusEvent] {
    try await snapshot(connection: connection, window: window).events
  }

  func snapshot(connection: CalendarConnection, window: CalendarWindow) async throws -> (
    resource: CalendarResource, events: [FocusEvent]
  ) {
    guard let id = connection.resourceIDs.first, let dateID = connection.datePropertyID else {
      throw CalendarAPIError.missingResource
    }
    let schema = try await schema(for: id)
    try schema.validate(dateID: dateID, notesID: connection.notesPropertyID)
    let properties = [schema.titleID, dateID, connection.notesPropertyID].compactMap { $0 }
    var query = try request(
      "data_sources/" + CalendarAPI.escaped(id) + "/query", properties: properties)
    query.httpMethod = "POST"
    query.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body: [String: Any] = [
      "result_type": "page", "page_size": 100,
      "filter": ["property": dateID, "date": ["is_not_empty": true]],
    ]
    var seen = Set<String>()
    var events: [FocusEvent] = []
    while true {
      query.httpBody = try JSONSerialization.data(withJSONObject: body)
      let page: Page = try await api.load(.notion, query)
      guard page.requestStatus?.type != "incomplete" else { throw CalendarAPIError.incomplete }
      for record in page.results {
        guard let row = record.value, row.object == "page", !row.inTrash else { continue }
        guard let date = row.properties.values.first(where: { $0.id == dateID }),
          date.type == "date"
        else {
          throw CalendarAPIError.selectProperties
        }
        guard let range = date.date,
          let start = range.parse(range.start), let end = range.end.flatMap(range.parse),
          start < window.end, end > window.start
        else { continue }
        let title = row.properties.values.first { $0.id == schema.titleID }?.title
        let notes = connection.notesPropertyID.flatMap { notesID in
          row.properties.values.first { $0.id == notesID && $0.type == "rich_text" }?.richText
        }
        events.append(
          FocusEvent(
            id: row.id, title: title?.map(\.plainText).joined() ?? "",
            notes: notes?.map(\.plainText).joined() ?? "", calendarName: schema.name, start: start,
            end: end, isAllDay: false, isCancelled: false))
      }
      guard page.hasMore else { break }
      guard let cursor = page.nextCursor, !cursor.isEmpty, seen.insert(cursor).inserted else {
        throw CalendarAPIError.incomplete
      }
      body["start_cursor"] = cursor
    }
    return (
      CalendarResource(id: id, name: schema.name),
      window.events(events, connectionID: connection.id, resourceID: id)
    )
  }
}
