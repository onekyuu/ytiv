import FocusCore
import Foundation

// REPORT requests expanded VEVENTs. Never schedule the master of an unexpanded series.
enum CalDAVEvents {
  private struct Field {
    let value: String
    let zone: String?

    var instant: Date? {
      guard value.range(of: #"^[0-9]{8}T[0-9]{6}Z?\z"#, options: .regularExpression) != nil else {
        return nil
      }
      let iso = value.replacingOccurrences(
        of: #"^(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)"#, with: "$1-$2-$3T$4:$5:$6",
        options: .regularExpression)
      if iso.hasSuffix("Z") { return CalendarEventValues.timestamp(iso) }
      guard let zone else { return nil }
      return CalendarEventValues.localTimestamp(iso, zone: zone)
    }

    var text: String {
      var output = ""
      var chars = value.makeIterator()
      while let char = chars.next() {
        if char == "\\", let next = chars.next() {
          output.append(next == "n" || next == "N" ? "\n" : next)
        } else {
          output.append(char)
        }
      }
      return output
    }
  }

  static func read(_ body: String, calendar: String) throws -> [FocusEvent] {
    let lines = body.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: #"\n[ \t]"#, with: "", options: .regularExpression)
      .split(separator: "\n")
    guard lines.first?.uppercased() == "BEGIN:VCALENDAR",
      lines.last?.uppercased() == "END:VCALENDAR"
    else { throw CalendarAPIError.incomplete }
    var result: [FocusEvent] = []
    var stack: [String] = []
    var fields: [String: Field] = [:]
    var found = false
    for line in lines {
      guard let colon = line.firstIndex(of: ":") else { throw CalendarAPIError.incomplete }
      let parts = line[..<colon].split(separator: ";")
      guard let name = parts.first?.uppercased() else { throw CalendarAPIError.incomplete }
      let value = String(line[line.index(after: colon)...])
      if name == "BEGIN" {
        stack.append(value.uppercased())
        if stack == ["VCALENDAR", "VEVENT"] {
          fields.removeAll()
          found = true
        }
      } else if name == "END" {
        guard stack.popLast() == value.uppercased() else { throw CalendarAPIError.incomplete }
        if stack == ["VCALENDAR"], value.uppercased() == "VEVENT",
          let event = try event(fields, calendar: calendar)
        {
          result.append(event)
        }
      } else if stack == ["VCALENDAR", "VEVENT"] {
        let zone = parts.dropFirst().first { $0.uppercased().hasPrefix("TZID=") }?
          .dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        fields[name] = Field(value: value, zone: zone)
      }
    }
    guard found, stack.isEmpty else { throw CalendarAPIError.incomplete }
    return result
  }

  private static func event(_ fields: [String: Field], calendar: String) throws -> FocusEvent? {
    guard fields["STATUS"]?.value.uppercased() != "CANCELLED",
      let start = fields["DTSTART"]?.instant
    else { return nil }
    guard fields["RRULE"] == nil, fields["RDATE"] == nil,
      let uid = fields["UID"]?.value, !uid.isEmpty
    else { throw CalendarAPIError.incomplete }
    let original = fields["RECURRENCE-ID"]
    guard
      let key = CalendarEventValues.occurrenceID(
        id: uid, series: original == nil ? nil : uid, original: original?.instant)
    else { return nil }
    var end = fields["DTEND"]?.instant
    if fields["DTEND"] == nil, let duration = fields["DURATION"]?.value,
      let match = duration.wholeMatch(
        of: #/P(?:(\d+)W|(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?)/#)
    {
      let units = [match.1, match.2, match.3, match.4, match.5]
      let seconds = zip(units, [604800.0, 86400, 3600, 60, 1]).reduce(0.0) {
        $0 + (Double($1.0 ?? "") ?? 0) * $1.1
      }
      if seconds.isFinite { end = start.addingTimeInterval(seconds) }
    }
    guard let end, end > start else { return nil }
    return FocusEvent(
      id: key, title: fields["SUMMARY"]?.text ?? "", notes: fields["DESCRIPTION"]?.text ?? "",
      calendarName: calendar, start: start, end: end, isAllDay: false, isCancelled: false)
  }
}
