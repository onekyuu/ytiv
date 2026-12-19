import EventKit
import FocusCore
import XCTest

@testable import Ytiv

final class CalendarFeedTests: XCTestCase {
  func testRecurringOccurrencesPreserveDetailsAndIdentity() throws {
    let store = EKEventStore()
    let calendar = EKCalendar(for: .event, eventStore: store)
    calendar.title = "日语学习"
    let event = EKEvent(eventStore: store)
    event.calendar = calendar
    event.title = "模拟面试"
    event.notes = "#JP"
    event.startDate = Date(timeIntervalSince1970: 1_800_000_000)
    event.endDate = event.startDate.addingTimeInterval(3000)
    let first = try XCTUnwrap(
      FocusEvent(event: event, itemID: "series", occurrence: event.startDate))
    XCTAssertEqual(first.calendarName, "日语学习")
    XCTAssertEqual(first.title, "模拟面试")
    XCTAssertEqual(first.notes, "#JP")
    XCTAssertEqual(first.start, event.startDate)
    XCTAssertEqual(first.end, event.endDate)
    XCTAssertFalse(first.isAllDay)
    XCTAssertFalse(first.isCancelled)
    let secondStart = first.start.addingTimeInterval(86400)
    event.startDate = secondStart
    event.endDate = secondStart.addingTimeInterval(3000)
    let second = try XCTUnwrap(FocusEvent(event: event, itemID: "series", occurrence: secondStart))
    XCTAssertNotEqual(first.id, second.id)
    event.endDate = secondStart.addingTimeInterval(3600)
    XCTAssertEqual(
      FocusEvent(event: event, itemID: "series", occurrence: secondStart)?.id, second.id)
  }

  func testMappedEventSelectsCalendarProfile() throws {
    let store = EKEventStore()
    let event = EKEvent(eventStore: store)
    event.calendar = EKCalendar(for: .event, eventStore: store)
    event.calendar.title = "练习"
    event.title = "模拟面试"
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    event.startDate = start
    event.endDate = start.addingTimeInterval(900)
    let mapped = try XCTUnwrap(CalendarFeed.map(event))
    var profile = FocusProfile(name: "日语")
    profile.calendars = ["练习"]
    var schedule = FocusSchedule()
    let state = schedule.evaluate(events: [mapped], profiles: [profile], at: start)
    XCTAssertEqual(state.current?.profile.id, profile.id)
    XCTAssertEqual(state.nextChange, event.endDate)
  }
}
