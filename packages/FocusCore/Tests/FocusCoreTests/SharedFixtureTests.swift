import FocusCore
import Foundation
import XCTest

final class SharedFixtureTests: XCTestCase {
  func testSharedCasesHaveInputsAndExplicitExpectations() throws {
    let timelines = try read("focus-timelines", as: [Timeline].self)
    let domains = try read("domain-rules", as: [Domain].self)
    let protocolData = try read("chrome-protocol", as: ProtocolCases.self)
    let valid = [
      protocolData.sync, protocolData.state, protocolData.pageState, protocolData.clear,
      protocolData.unlock,
    ]
    XCTAssertEqual(valid.map(\.type), ["sync", "state", "state", "clear", "unlock"])
    let messages = valid.count + protocolData.invalidRequests.count + protocolData.invalidReplies.count
    let steps = timelines.reduce(0) { $0 + $1.steps.count }
    print("timelines, steps, domains, protocol = \(timelines.count), \(steps), \(domains.count), \(messages)")
    XCTAssertEqual([timelines.count, steps, domains.count, messages], [7, 25, 9, 12])
    XCTAssertEqual(Set(timelines.map(\.id)).count, timelines.count)
    for timeline in timelines {
      XCTAssertFalse(timeline.steps.isEmpty)
      var previous = -1
      for step in timeline.steps {
        XCTAssertGreaterThanOrEqual(step.at, previous)
        previous = step.at
        let expected = step.expected
        XCTAssertEqual(expected.event == nil, expected.profile == nil)
        if let event = expected.event, let profile = expected.profile {
          XCTAssertTrue(timeline.events.contains { $0.id == event })
          XCTAssertTrue(timeline.profiles.contains { $0.id == profile })
        }
        if let next = expected.next { XCTAssertGreaterThan(next, step.at) }
      }
    }
  }

  private func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../fixtures/\(name).json")
    return try JSONDecoder().decode(type, from: Data(contentsOf: url))
  }

  private struct Domain: Decodable {
    let mode, host: String
    let domains: [String]
    let allowed: Bool
  }

  private struct ProtocolCases: Decodable {
    struct Message: Decodable { let type: String }
    let sync, state, pageState, clear, unlock: Message
    let invalidRequests, invalidReplies: [Message?]
  }

  func testSharedTimelineDecisions() throws {
    let timelines = try read("focus-timelines", as: [Timeline].self)
    var count = 0
    for timeline in timelines {
      try replay(timeline)
      count += timeline.steps.count
      print("timeline \(timeline.id): \(timeline.steps.count)")
    }
    XCTAssertEqual(count, 25)
  }

  private func replay(_ timeline: Timeline) throws {
    let base = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-20T09:00:00Z"))
    func date(_ seconds: Int) -> Date { base.addingTimeInterval(Double(seconds)) }
    var profiles = timeline.profiles.map { input in
      var profile = FocusProfile(name: input.id)
      profile.tags = input.tags ?? []
      profile.calendars = input.calendars ?? []
      profile.appIDs = input.blockedApps ?? []
      profile.domains = input.blockedDomains ?? []
      profile.applicationMode = .block
      profile.websiteMode = .block
      return profile
    }
    var events = timeline.events.map {
      FocusEvent(
        id: $0.id, title: $0.title ?? "", notes: $0.notes ?? "", calendarName: $0.calendar ?? "",
        start: date($0.start), end: date($0.end), isAllDay: false, isCancelled: false)
    }
    var schedule = FocusSchedule()
    var exceptions = FocusExceptions()
    var previous: FocusSession?
    for step in timeline.steps {
      let label = "\(timeline.id) @ \(step.at)"
      if let edit = step.editProfile {
        let index = try XCTUnwrap(profiles.firstIndex { $0.name == edit.id }, label)
        profiles[index].appIDs = edit.blockedApps
      }
      if let edit = step.editEvent {
        let index = try XCTUnwrap(events.firstIndex { $0.id == edit.id }, label)
        events[index].end = date(edit.end)
      }
      let decision = schedule.evaluate(events: events, profiles: profiles, at: date(step.at))
      let current = decision.current
      if previous?.event.id != current?.event.id || previous?.profile.id != current?.profile.id {
        exceptions = FocusExceptions()
      }
      previous = current
      let now = TimeInterval(step.at)
      switch step.action {
      case .hold:
        let target = try accessTarget(XCTUnwrap(step.target))
        exceptions.beginHold(target, reason: "test", at: now)
      case .cancel:
        exceptions.cancel()
      case .complete:
        XCTAssertNotNil(exceptions.completeHold(at: now), label)
      case nil:
        break
      }
      exceptions.expire(at: now)
      let expected = step.expected
      XCTAssertEqual(current?.event.id, expected.event, label)
      XCTAssertEqual(current?.profile.name, expected.profile, label)
      XCTAssertEqual(decision.nextChange, expected.next.map(date), label)
      if let apps = expected.blockedApps {
        XCTAssertEqual(current?.profile.appIDs, apps, label)
      }
      XCTAssertEqual(Set(exceptions.grants.keys), Set(try expected.grants.map(accessTarget)), label)
    }
  }

  private func accessTarget(_ input: String) throws -> AccessTarget {
    let parts = input.split(separator: ":", maxSplits: 1)
    guard parts.count == 2 else { throw CocoaError(.fileReadCorruptFile) }
    switch parts[0] {
    case "app": return .application(String(parts[1]))
    case "site": return .website(String(parts[1]))
    default: throw CocoaError(.fileReadCorruptFile)
    }
  }

  private struct Timeline: Decodable {
    struct Profile: Decodable {
      let id: String
      let tags, calendars, blockedApps, blockedDomains: [String]?
    }
    struct Event: Decodable {
      let id: String
      let start, end: Int
      let title, notes, calendar: String?
    }
    struct Step: Decodable {
      enum Action: String, Decodable { case hold, cancel, complete }
      struct ProfileEdit: Decodable {
        let id: String
        let blockedApps: [String]
      }
      struct EventEdit: Decodable {
        let id: String
        let end: Int
      }
      struct Expected: Decodable {
        let event, profile: String?
        let next: Int?
        let grants: [String]
        let blockedApps: [String]?
      }
      let at: Int
      let editProfile: ProfileEdit?
      let editEvent: EventEdit?
      let action: Action?
      let target: String?
      let expected: Expected
    }
    let id: String
    let profiles: [Profile]
    let events: [Event]
    let steps: [Step]
  }

  func testSharedTagValidationAndMatching() throws {
    struct Example: Decodable {
      let tag: String
      let valid: Bool
    }
    let start = Date(timeIntervalSince1970: 0)
    for item in try read("tag-rules", as: [Example].self) {
      var profile = FocusProfile(name: "学习")
      profile.tags = [item.tag]
      XCTAssertEqual(profile.validationIssue == nil, item.valid, item.tag)
      let event = FocusEvent(
        id: "one", title: "练习（\(item.tag)）", notes: "", calendarName: "",
        start: start, end: start.addingTimeInterval(3600), isAllDay: false, isCancelled: false)
      var schedule = FocusSchedule()
      let decision = schedule.evaluate(events: [event], profiles: [profile], at: start)
      XCTAssertEqual(decision.current != nil, item.valid, item.tag)
    }
  }
}
