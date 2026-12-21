import EventKit
import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class LiveCalendarTests: XCTestCase {
  func testTwoCalendarSessionsWithABreak() async throws {
    guard let name = ProcessInfo.processInfo.environment["YTIV_TEST_CALENDAR"], !name.isEmpty else {
      throw XCTSkip("Supply the name of a dedicated test calendar.")
    }
    let store = EKEventStore()
    let granted = try await store.requestFullAccessToEvents()
    guard granted else { return XCTFail("Calendar access denied") }
    // Pin the same read-only window on reruns even if the first short appointment just ended.
    let start: Date
    if let origin = ProcessInfo.processInfo.environment["YTIV_PAIR_START"] {
      start = try XCTUnwrap(ISO8601DateFormatter().date(from: origin), "Use an ISO 8601 start time")
    } else {
      start = Date()
    }
    let events = try await CalendarFeed().events(at: start, calendarName: name)
      .filter { !$0.isAllDay && !$0.isCancelled && $0.start < $0.end && $0.end > start }
      .sorted { $0.start < $1.start }
    guard let first = events.first, let second = events.first(where: { $0.start > first.end })
    else {
      throw XCTSkip("Two timed events with a break are required in the selected seven-day window.")
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let library = ProfileLibrary(url: directory.appendingPathComponent("settings.json"))
    XCTAssertTrue(library.profiles.isEmpty)
    library.create()
    var fields = ProfileFields(profile: try XCTUnwrap(library.draft))
    fields.profile.name = "日语面试"
    fields.profile.calendars = [name]
    fields.tagText = "#jp"
    fields.profile.applicationMode = .allow
    fields.profile.appIDs = ["md.obsidian", "org.mpz-player.mpz", "io.mpv", "com.google.Chrome"]
    fields.profile.websiteMode = .allow
    fields.domainText = "chatgpt.com"
    library.save(fields.value)
    XCTAssertEqual(library.profiles.count, 1)
    let pair = [first, second]
    var clock = first.start.addingTimeInterval(-1)
    let monitor = FocusMonitor(
      profiles: { library.profiles }, now: { clock }, chromeRunning: { false },
      read: { _ in pair })
    let chrome = ChromeSession(monitor: monitor)
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    for (instant, expected) in [
      (clock, nil), (first.start, first), (first.end, nil),
      (second.start, second), (second.end, nil),
    ] as [(Date, FocusEvent?)] {
      clock = instant
      await monitor.refresh()
      XCTAssertTrue(monitor.current?.event.id == expected?.id)
      XCTAssertTrue(monitor.isAllowed(.application("md.obsidian")))
      XCTAssertEqual(monitor.isAllowed(.application("com.tencent.xinWeChat")), expected == nil)
      XCTAssertEqual(monitor.isAllowed(.website("www.youtube.com")), expected == nil)
      XCTAssertTrue(monitor.isAllowed(.website("chatgpt.com")))
      let data = try XCTUnwrap(chrome.reply(to: sync))
      let reply = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
      XCTAssertEqual(reply["type"] as? String, expected == nil ? "clear" : "state")
      if let expected {
        XCTAssertTrue(reply["endMs"] as? Int64 == Int64(expected.end.timeIntervalSince1970 * 1000))
        XCTAssertEqual(reply["domains"] as? [String], ["chatgpt.com"])
      }
    }
    if let path = ProcessInfo.processInfo.environment["YTIV_PAIR_DIRECTORY"] {
      // Export only relative durations and the fresh profile, never EventKit data or identifiers.
      let out = URL(fileURLWithPath: path, isDirectory: true)
      let lengths = [
        first.end.timeIntervalSince(first.start), second.start.timeIntervalSince(first.end),
        second.end.timeIntervalSince(second.start),
      ]
      try FileManager.default.copyItem(
        at: directory.appendingPathComponent("settings.json"),
        to: out.appendingPathComponent("settings.json"))
      try JSONEncoder().encode(lengths).write(
        to: out.appendingPathComponent("intervals.json"), options: .withoutOverwriting)
    }
  }

  func testReadOnlyTimedEvent() async throws {
    guard let name = ProcessInfo.processInfo.environment["YTIV_TEST_CALENDAR"], !name.isEmpty else {
      throw XCTSkip("Set TEST_RUNNER_YTIV_TEST_CALENDAR to opt in.")
    }
    let store = EKEventStore()
    let granted = try await store.requestFullAccessToEvents()
    guard granted else { return XCTFail("Calendar access denied") }
    let calendars = store.calendars(for: .event).filter { $0.title == name }
    guard calendars.count == 1 else { return XCTFail("Expected a unique test calendar") }
    let start = Date()
    let end = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 7, to: start))
    func snapshot() -> [String: Date] {
      let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
      var versions = [String: Date]()
      for event in store.events(matching: predicate)
      where !event.isAllDay && event.status != .canceled {
        versions[event.calendarItemIdentifier + String(event.startDate.timeIntervalSince1970)] =
          event.lastModifiedDate ?? .distantPast
      }
      return versions
    }
    let before = snapshot()
    let events = try await CalendarFeed().events(at: start, calendarName: name)
    let occurrence = try XCTUnwrap(
      events.first { !$0.isAllDay && !$0.isCancelled && $0.end > start })
    XCTAssertTrue(events.allSatisfy { $0.calendarName == name })
    var profile = FocusProfile(name: "日历测试")
    profile.calendars = [name]
    var schedule = FocusSchedule()
    let match = schedule.evaluate(
      events: [occurrence], profiles: [profile], at: max(start, occurrence.start))
    XCTAssertTrue(match.current?.profile.id == profile.id)
    XCTAssertTrue(match.nextChange == occurrence.end)
    let result = await CalendarProbe.run(name: name)
    XCTAssertEqual(result, before.isEmpty ? .empty : .found)
    XCTAssertFalse(before.isEmpty, "No timed event in next seven days")
    XCTAssertTrue(before == snapshot(), "Calendar changed")
  }
}
