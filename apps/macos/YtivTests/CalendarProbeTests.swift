import XCTest

@testable import Ytiv

@MainActor
final class CalendarProbeTests: XCTestCase {
  func testAuthorizedReadsOnlyRequestedCalendarAndSkipsAllDay() async {
    let result = await CalendarProbe.check(
      name: "Demo", request: { true },
      read: { name in
        XCTAssertEqual(name, "Demo")
        return [.init(allDay: true, cancelled: false), .init(allDay: false, cancelled: false)]
      })
    XCTAssertEqual(result, .found)
  }

  func testDeniedNeverQueriesEvents() async {
    let result = await CalendarProbe.check(
      name: "Demo", request: { false },
      read: { _ in
        XCTFail("Denied access must not query events")
        return []
      })
    XCTAssertEqual(result, .denied)
  }

  func testCalendarUsageDescription() throws {
    let message = try XCTUnwrap(
      Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") as? String)
    XCTAssertFalse(message.isEmpty)
  }

  func testExcludesCancelledAndAllDayEvents() async {
    let result = await CalendarProbe.check(
      name: "Demo", request: { true },
      read: { _ in
        [.init(allDay: true, cancelled: false), .init(allDay: false, cancelled: true)]
      })
    XCTAssertEqual(result, .empty)
  }

  func testAuthorizationFailureIsNotAnEmptyCalendar() async {
    let result = await CalendarProbe.check(
      name: "Demo", request: { throw CocoaError(.userCancelled) }, read: { _ in [] })
    XCTAssertEqual(result, .failed)
  }
}
