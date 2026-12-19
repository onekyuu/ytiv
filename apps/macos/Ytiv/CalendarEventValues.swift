import Foundation

enum CalendarEventValues {
  static func timestamp(_ value: String) -> Date? {
    guard value.contains("T"),
      value.range(of: #"(Z|[+-][0-9]{2}:[0-9]{2})$"#, options: .regularExpression) != nil
    else { return nil }
    return try? Date(
      value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains(".")))
  }

  static func localTimestamp(_ value: String, zone: String) -> Date? {
    guard let timeZone = TimeZone(identifier: zone), let civil = timestamp(value + "Z") else {
      return nil
    }
    // Test both sides of a local offset change. A gap has no match and a fold has two.
    let offsets = Set(
      [-86400.0, 0, 86400.0].map {
        timeZone.secondsFromGMT(for: civil.addingTimeInterval($0))
      })
    let matches = offsets.compactMap { offset -> Date? in
      let instant = civil.addingTimeInterval(-TimeInterval(offset))
      return timeZone.secondsFromGMT(for: instant) == offset ? instant : nil
    }
    return matches.count == 1 ? matches.first : nil
  }

  static func occurrenceID(id: String, series: String?, original: Date?) -> String? {
    guard !id.isEmpty else { return nil }
    guard let series else { return "event:" + id }
    guard !series.isEmpty, let original else { return nil }
    return "series:\(series.utf8.count):\(series):\(original.timeIntervalSince1970)"
  }

  static func visibleText(_ html: String) -> String {
    guard html.contains("<") || html.contains("&") else { return html }
    // Parse inert markup locally. Never render HTML or fetch embedded resources.
    let markup = "<html><head><meta charset=\"utf-8\"></head><body>" + html + "</body></html>"
    guard
      let document = try? XMLDocument(
        xmlString: markup, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
      let root = document.rootElement()
    else { return "" }
    var output = ""
    func append(_ node: XMLNode) {
      if node.kind == .text {
        output += node.stringValue ?? ""
        return
      }
      guard let element = node as? XMLElement else { return }
      let tag = element.name?.lowercased() ?? ""
      guard
        !["head", "style", "script", "noscript", "template", "iframe", "object", "svg"].contains(
          tag),
        element.attribute(forName: "hidden") == nil
      else { return }
      if let style = element.attribute(forName: "style")?.stringValue,
        style.range(
          of:
            #"(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)(?:\s*!important)?\s*(?:;|$)"#,
          options: [.caseInsensitive, .regularExpression]) != nil
      {
        return
      }
      let block = [
        "br", "p", "div", "li", "tr", "td", "hr", "section", "blockquote", "h1", "h2", "h3", "pre",
      ].contains(tag)
      if block { output += " " }
      for child in element.children ?? [] { append(child) }
      if block { output += " " }
    }
    append(root)
    return output.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
