import FocusCore
import XCTest

final class FocusScheduleTests: XCTestCase {
  private let nine = Date(timeIntervalSince1970: 32_400)
  private var schedule = FocusSchedule()

  private func profile(_ name: String, tags: [String] = [], calendars: [String] = [])
    -> FocusProfile
  {
    var profile = FocusProfile(name: name)
    profile.tags = tags
    profile.calendars = calendars
    return profile
  }

  private func event(
    _ id: String, title: String = "", notes: String = "", calendar: String = "",
    start: Int = 0, end: Int = 60, allDay: Bool = false, cancelled: Bool = false
  ) -> FocusEvent {
    FocusEvent(
      id: id, title: title, notes: notes, calendarName: calendar, start: minute(start),
      end: minute(end), isAllDay: allDay, isCancelled: cancelled)
  }

  private func minute(_ offset: Int) -> Date {
    nine.addingTimeInterval(TimeInterval(offset * 60))
  }

  func testFullTagInTitleOrNotesIgnoringCase() {
    let interview = profile("日语面试", tags: ["#jp"])
    let events = [
      event("title", title: "练习 #JP"),
      event("notes", notes: "提纲\n#Jp"),
      event("prefix", title: "#japanese"),
      event("plain", title: "日语面试"),
      event("fragment", notes: "https://example.org/#jp"),
    ]
    for item in events {
      let result = schedule.evaluate(events: [item], profiles: [interview], at: nine)
      let expected = ["title", "notes"].contains(item.id) ? interview.id : nil
      XCTAssertEqual(result.current?.profile.id, expected, item.id)
    }
  }

  func testCalendarFallbackSkipsDisabledAndUnconfiguredProfiles() {
    var disabled = profile("停用", tags: ["#jp"], calendars: ["日语学习"])
    disabled.isEnabled = false
    let study = profile("学习", calendars: ["日语学习"])
    let profiles = [profile("草稿"), disabled, study]
    let matched = event("fallback", title: "#jp", calendar: "日语学习")
    XCTAssertEqual(
      schedule.evaluate(events: [matched], profiles: profiles, at: nine).current?.profile.id,
      study.id)
    let unrelated = event("other", title: "#jp", calendar: "日语学习计划")
    XCTAssertNil(schedule.evaluate(events: [unrelated], profiles: profiles, at: nine).current)
  }

  func testAllDayAndCancelledNeverParticipate() {
    let study = profile("学习", tags: ["#jp"], calendars: ["学习"])
    let events = [
      event("holiday", title: "#jp", allDay: true),
      event("cancelled", calendar: "学习", cancelled: true),
    ]
    for item in events {
      let result = schedule.evaluate(events: [item], profiles: [study], at: nine)
      XCTAssertNil(result.current, item.id)
      XCTAssertNil(result.nextChange, item.id)
    }
  }

  func testTagBoundariesKeepCompoundTagsIntact() {
    let profile = profile("面试", tags: ["#jp"])
    for title in ["练习（#JP）", "任务 #jp，#work", "备注：#jp。"] {
      let result = schedule.evaluate(
        events: [event(title, title: title)], profiles: [profile], at: nine)
      XCTAssertEqual(result.current?.profile.id, profile.id, title)
    }
    for title in ["#jp-interview", "#jp_2", "#jp語", "prefix#jp"] {
      XCTAssertNil(
        schedule.evaluate(events: [event(title, title: title)], profiles: [profile], at: nine)
          .current)
    }
  }

  func testEarlierTaggedEventBeatsLaterCalendarWithoutMergingRules() throws {
    var study = profile("学习", calendars: ["日语学习"])
    study.websiteMode = .block
    study.domains = ["youtube.com"]
    var interview = profile("面试", tags: ["#jp"])
    interview.applicationMode = .allow
    interview.appIDs = ["io.mpv"]
    let calendar = event("reading", calendar: "日语学习", start: 10)
    let tagged = event("interview", title: "#jp", calendar: "日语学习")
    for order in [[calendar, tagged], [tagged, calendar]] {
      var schedule = FocusSchedule()
      let result = schedule.evaluate(events: order, profiles: [study, interview], at: minute(15))
      let current = try XCTUnwrap(result.current)
      XCTAssertEqual(current.event.id, "interview")
      XCTAssertEqual(current.profile, interview)
    }
  }

  func testEqualMatchTypeUsesLaterStartThenProfileOrder() {
    let first = profile("阅读", tags: ["#read"], calendars: ["阅读"])
    let second = profile("练习", tags: ["#jp"], calendars: ["日语"])
    let profiles = [first, second]
    let early = event("early", title: "#read")
    let late = event("late", title: "#jp", start: 10)
    let simultaneous = event("same", title: "#read", start: 10)
    let both = event("both", title: "#jp #read")
    for (events, expected) in [
      ([early, late], "late"), ([late, early], "late"),
      ([late, simultaneous], "same"), ([simultaneous, late], "same"),
      ([event("new", calendar: "日语", start: 10), event("old", calendar: "阅读")], "new"),
    ] {
      var schedule = FocusSchedule()
      XCTAssertEqual(
        schedule.evaluate(events: events, profiles: profiles, at: minute(15)).current?.event.id,
        expected)
    }
    XCTAssertEqual(
      schedule.evaluate(events: [both], profiles: profiles, at: nine).current?.profile.id, first.id)
  }

  func testTiedOccurrencesOfSameProfileHaveStableIdentity() {
    let profiles = [profile("学习", tags: ["#jp"])]
    let events = [event("b", title: "#jp"), event("a", title: "#jp")]
    var other = FocusSchedule()
    let left = schedule.evaluate(events: events, profiles: profiles, at: nine)
    let right = other.evaluate(events: events.reversed(), profiles: profiles, at: nine)
    XCTAssertNotNil(left.current)
    XCTAssertEqual(left.current?.event.id, right.current?.event.id)
  }

  func testTwoSessionsWithBreakAndExactBoundaries() {
    let profiles = [profile("面试", tags: ["#jp"])]
    let events = [
      event("first", title: "#jp", end: 50), event("second", title: "#jp", start: 60, end: 110),
    ]
    let expected: [(Int, String?, Int?)] = [
      (-1, nil, 0), (0, "first", 50), (49, "first", 50),
      (50, nil, 60), (60, "second", 110), (110, nil, nil),
    ]
    for (now, id, next) in expected {
      let decision = schedule.evaluate(events: events, profiles: profiles, at: minute(now))
      XCTAssertEqual(decision.current?.event.id, id, "offset: \(now)")
      XCTAssertEqual(decision.nextChange, next.map(minute), "offset: \(now)")
    }
  }

  func testOverrideRestoresPreviousModeAndSkipsHiddenBoundaries() {
    let profiles = [profile("学习", calendars: ["学习"]), profile("面试", tags: ["#jp"])]
    let events = [
      event("study", calendar: "学习", end: 120),
      event("interview", title: "#jp", start: 30, end: 60),
      event("hidden", calendar: "学习", start: 35, end: 45),
      event("unrelated", title: "普通日程", start: 5),
    ]
    let expected = [
      (0, "study", 30), (30, "interview", 60), (40, "interview", 60), (60, "study", 120),
    ]
    for (now, id, next) in expected {
      let result = schedule.evaluate(events: events, profiles: profiles, at: minute(now))
      XCTAssertEqual(result.current?.event.id, id)
      XCTAssertEqual(result.nextChange, minute(next))
    }
  }

  func testBackToBackOccurrencesIgnoreInvalidIntervals() {
    let profiles = [profile("学习", tags: ["#jp"])]
    let events = [
      event("first", title: "#jp", end: 50),
      event("empty", title: "#jp", start: 10, end: 10),
      event("inverted", title: "#jp", start: 20, end: 15),
      event("second", title: "#jp", start: 50, end: 100),
    ]
    let before = schedule.evaluate(events: events, profiles: profiles, at: nine)
    XCTAssertEqual(before.current?.event.id, "first")
    XCTAssertEqual(before.nextChange, minute(50))
    let boundary = schedule.evaluate(events: events, profiles: profiles, at: minute(50))
    XCTAssertEqual(boundary.current?.event.id, "second")
    XCTAssertEqual(boundary.current?.profile.id, profiles[0].id)
    XCTAssertEqual(boundary.nextChange, minute(100))
  }

  func testRuleEditsWaitForNextInstanceButEndTimeChangesImmediately() throws {
    var study = profile("学习", calendars: ["学习"])
    study.websiteMode = .block
    study.domains = ["youtube.com"]
    study.applicationMode = .allow
    study.appIDs = ["md.obsidian"]
    var first = event("today", calendar: "学习", end: 50)
    let second = event("next", calendar: "学习", start: 60, end: 110)
    let initial = schedule.evaluate(events: [first, second], profiles: [study], at: nine)
    XCTAssertEqual(initial.nextChange, minute(50))
    study.domains = []
    study.appIDs.append("io.mpv")
    first.end = minute(55)
    let edited = schedule.evaluate(events: [first, second], profiles: [study], at: minute(45))
    let session = try XCTUnwrap(edited.current)
    XCTAssertEqual(session.profile.domains, ["youtube.com"])
    XCTAssertFalse(session.profile.permits(appID: "io.mpv"))
    XCTAssertEqual(session.event.end, minute(55))
    XCTAssertEqual(edited.nextChange, minute(55))
    let next = schedule.evaluate(events: [first, second], profiles: [study], at: minute(60))
    XCTAssertEqual(next.current?.profile, study)
  }

  func testCoveredInstanceKeepsItsSnapshotUntilItEnds() {
    var study = profile("学习", calendars: ["学习"])
    study.websiteMode = .block
    study.domains = ["youtube.com"]
    let tagged = profile("面试", tags: ["#jp"])
    let events = [
      event("study", calendar: "学习", end: 120),
      event("interview", title: "#jp", start: 30, end: 60),
    ]
    let initial = schedule.evaluate(events: events, profiles: [study, tagged], at: nine)
    study.domains.removeAll()
    let covered = schedule.evaluate(events: events, profiles: [study, tagged], at: minute(30))
    XCTAssertEqual(covered.current?.profile, tagged)
    let resumed = schedule.evaluate(events: events, profiles: [study, tagged], at: minute(60))
    XCTAssertEqual(resumed.current?.profile, initial.current?.profile)
  }

  func testEditingProfileTriggersDoesNotEndSessionButEditingEventDoes() {
    var interview = profile("面试", tags: ["#jp"])
    let study = profile("学习", calendars: ["学习"])
    var item = event("today", title: "#jp", calendar: "学习")
    let initial = schedule.evaluate(events: [item], profiles: [interview, study], at: nine)
    XCTAssertEqual(initial.current?.profile.id, interview.id)
    interview.tags = ["#new"]
    let edited = schedule.evaluate(events: [item], profiles: [interview, study], at: minute(5))
    XCTAssertEqual(edited.current?.profile.id, interview.id)
    item.title = "复习"
    let retagged = schedule.evaluate(events: [item], profiles: [interview, study], at: minute(6))
    XCTAssertEqual(retagged.current?.profile.id, study.id)
    item.isCancelled = true
    let cancelled = schedule.evaluate(events: [item], profiles: [interview, study], at: minute(7))
    XCTAssertNil(cancelled.current)
    XCTAssertNil(cancelled.nextChange)
  }

  func testCalendarRetagUsesCurrentConfigurationForNewMode() {
    let reading = profile("阅读", tags: ["#read"])
    let interview = profile("面试", tags: ["#jp"])
    var item = event("one", title: "#read")
    XCTAssertEqual(
      schedule.evaluate(events: [item], profiles: [reading], at: nine).current?.profile.id,
      reading.id)
    item.title = "#jp"
    let result = schedule.evaluate(events: [item], profiles: [interview], at: minute(5))
    XCTAssertEqual(result.current?.profile.id, interview.id)
  }

  func testMovingEventIntoFutureDiscardsOldRulesBeforeComputingNextChange() {
    var study = profile("学习", tags: ["#read"])
    var item = event("one", title: "#read")
    XCTAssertNotNil(schedule.evaluate(events: [item], profiles: [study], at: nine).current)
    study.isEnabled = false
    item.start = minute(30)
    let result = schedule.evaluate(events: [item], profiles: [study], at: minute(5))
    XCTAssertNil(result.current)
    XCTAssertNil(result.nextChange)
  }

  func testChangingOtherEventTagsKeepsRulesWhenWinningModeIsUnchanged() {
    var study = profile("学习", tags: ["#read"])
    study.websiteMode = .block
    study.domains = ["youtube.com"]
    var item = event("one", title: "#read")
    let original = schedule.evaluate(events: [item], profiles: [study], at: nine)
    XCTAssertEqual(original.current?.profile.domains, ["youtube.com"])
    item.notes = "稍后复习 #todo"
    study.domains = []
    let result = schedule.evaluate(events: [item], profiles: [study], at: minute(5))
    XCTAssertEqual(result.current?.profile.domains, ["youtube.com"])
  }
}
