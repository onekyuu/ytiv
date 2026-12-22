import FocusCore
import XCTest

final class ManualFocusTests: XCTestCase {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let mode = FocusProfile(name: "写作")

  func testConflictsAndLateCalendar() throws {
    struct Row: Decodable {
      let start, minutes: Int
      let conflict: Bool
    }
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../fixtures/manual-focus.json")
    var work = FocusProfile(name: "工作")
    work.tags = ["#work"]
    let profiles = [mode, work]
    func at(_ m: Int) -> Date { now.addingTimeInterval(Double(m) * 60) }
    let event = FocusEvent(
      id: "work", title: "#work", notes: "", calendarName: "x",
      start: at(120), end: at(180), isAllDay: false, isCancelled: false)
    for row in try JSONDecoder().decode([Row].self, from: Data(contentsOf: url)) {
      var schedule = FocusSchedule()
      let problem = schedule.plan(
        profile: mode, start: at(row.start), minutes: row.minutes,
        at: now, events: [event], profiles: profiles)
      XCTAssertEqual(problem != nil, row.conflict)
      XCTAssertEqual(schedule.manual == nil, row.conflict)
    }
    var overnight = FocusSchedule()
    let midnight = Date(timeIntervalSince1970: 86400)
    XCTAssertNil(
      overnight.plan(
        profile: mode, start: midnight.addingTimeInterval(-600), minutes: 30,
        at: midnight.addingTimeInterval(-3600), events: [], profiles: profiles))
    XCTAssertEqual(
      overnight.evaluate(events: [], profiles: profiles, at: midnight).current?.event.end,
      midnight.addingTimeInterval(1200))
    var s = FocusSchedule()
    XCTAssertNotNil(
      s.plan(
        profile: mode, start: at(200), minutes: 5, at: at(120), events: [event], profiles: profiles)
    )
    var ordinary = event
    ordinary.title = "普通"
    XCTAssertNil(
      s.plan(
        profile: mode, start: at(60), minutes: 180, at: now, events: [ordinary], profiles: profiles)
    )
    let first = s.evaluate(events: [event], profiles: profiles, at: at(60))
    XCTAssertEqual(first.current?.profile, mode)
    XCTAssertEqual(first.nextChange, at(120))
    XCTAssertEqual(
      s.evaluate(events: [event], profiles: profiles, at: at(120)).current?.profile, work)
    XCTAssertEqual(s.evaluate(events: [], profiles: [], at: at(180)).current?.profile, mode)
    XCTAssertNil(s.evaluate(events: [], profiles: [], at: at(240)).current)
  }

  func testFullyCoveredAndDisabledReservation() throws {
    var mode = mode
    mode.tags = ["#work"]
    var s = FocusSchedule()
    let start = now.addingTimeInterval(60)
    let event = FocusEvent(
      id: "work", title: "#work", notes: "", calendarName: "x", start: now,
      end: now.addingTimeInterval(180), isAllDay: false, isCancelled: false)
    XCTAssertNil(
      s.plan(profile: mode, start: start, minutes: 1, at: now, events: [], profiles: [mode]))
    XCTAssertEqual(
      s.evaluate(events: [event], profiles: [mode], at: start).current?.event.id, "work")
    XCTAssertFalse(s.manualStarted)
    XCTAssertNil(s.evaluate(events: [], profiles: [mode], at: event.end).current)
    XCTAssertNil(s.manual)
    XCTAssertNil(
      s.plan(profile: mode, start: start, minutes: 1, at: now, events: [], profiles: [mode]))
    mode.isEnabled = false
    XCTAssertNil(s.evaluate(events: [], profiles: [mode], at: now).current)
    XCTAssertNotNil(s.manualNotice)
    XCTAssertNil(s.manual)
    XCTAssertNil(FocusSchedule.manualEnd(start: now, minutes: .max))
  }

  func testCreateAndCancel() throws {
    var schedule = FocusSchedule()
    XCTAssertNotNil(
      schedule.plan(profile: mode, start: now, minutes: 0, at: now, events: [], profiles: [mode]))
    XCTAssertNil(
      schedule.plan(
        profile: mode, start: now.addingTimeInterval(60), minutes: 30, at: now, events: [],
        profiles: [mode]))
    XCTAssertNotNil(
      schedule.plan(profile: mode, start: now, minutes: 1, at: now, events: [], profiles: [mode]))
    schedule.cancelReservation()
    XCTAssertNil(schedule.manual)
    XCTAssertNil(
      schedule.plan(profile: mode, start: now, minutes: 25, at: now, events: [], profiles: [mode]))
    XCTAssertEqual(schedule.evaluate(events: [], profiles: [mode], at: now).current?.profile, mode)
    schedule.cancelReservation()
    XCTAssertNotNil(schedule.manual)
    XCTAssertNil(
      schedule.evaluate(events: [], profiles: [mode], at: now.addingTimeInterval(1500)).current)
    XCTAssertNil(schedule.manual)
  }
}
