import EventKit
import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class LiveCalendarTests: XCTestCase {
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
