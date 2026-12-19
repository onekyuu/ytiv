import AppKit
import EventKit
import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class FocusMonitorTests: XCTestCase {
  private let nine = Date(timeIntervalSince1970: 32_400)
  private var profile: FocusProfile {
    var result = FocusProfile(name: "面试")
    result.tags = ["#jp"]
    result.websiteMode = .allow
    result.domains = ["chatgpt.com"]
    return result
  }

  private var event: FocusEvent {
    FocusEvent(
      id: "one", title: "模拟问答", notes: "#jp", calendarName: "练习", start: nine,
      end: nine.addingTimeInterval(3000), isAllDay: false, isCancelled: false)
  }

  func testLaunchDuringEventUsesActualTimeAndSnapshot() async throws {
    let start = nine.addingTimeInterval(1200)
    var mode = profile
    var item = event
    let monitor = FocusMonitor(profiles: { [mode] }, now: { start }, read: { _ in [item] })
    await monitor.refresh()
    let session = try XCTUnwrap(monitor.current)
    XCTAssertEqual(session.event.title, "模拟问答")
    XCTAssertEqual(monitor.remaining, 1800)
    item.end = start.addingTimeInterval(25)
    mode.domains = ["example.org"]
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.domains, ["chatgpt.com"])
    XCTAssertEqual(monitor.remaining, 25)
    item.isCancelled = true
    await monitor.refresh()
    XCTAssertNil(monitor.current)
  }

  func testAutomaticStartBoundaryAndWakeAfterEnd() async throws {
    let events = [event]
    let mode = profile
    var clock = nine.addingTimeInterval(-30)
    let monitor = FocusMonitor(profiles: { [mode] }, now: { clock }, read: { _ in events })
    await monitor.start()
    defer { monitor.stop() }
    XCTAssertNil(monitor.current)
    clock = nine
    try await Task.sleep(for: .milliseconds(1500))
    XCTAssertEqual(monitor.remaining, 3000)
    clock = nine.addingTimeInterval(400)
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertEqual(monitor.remaining, 2600)
    clock = nine.addingTimeInterval(3050)
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    try await Task.sleep(for: .milliseconds(150))
    XCTAssertNil(monitor.current)
    XCTAssertEqual(monitor.remaining, 0)
  }

  func testCalendarChangeRecomputesWithoutWaitingForTimer() async throws {
    var item = event
    let mode = profile
    let time = nine
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    await monitor.start()
    defer { monitor.stop() }
    XCTAssertEqual(monitor.remaining, 3000)
    item.end = time.addingTimeInterval(40)
    NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(monitor.remaining, 40)
    item.isCancelled = true
    NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertNil(monitor.current)
  }

  func testRevokingAndRestoringAccessStopsReadsAndReevaluates() async {
    let item = event
    let time = nine
    var mode = profile
    var permission = CalendarAccess.granted
    var deniedRead = false
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, access: { permission },
      read: { _ in
        if permission != .granted { deniedRead = true }
        return [item]
      })
    await monitor.refresh()
    XCTAssertNotNil(monitor.current)
    permission = .denied
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(monitor.remaining, 0)
    XCTAssertEqual(monitor.access, .denied)
    XCTAssertFalse(deniedRead)
    permission = .granted
    mode.domains = ["example.org"]
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.domains, ["example.org"])
  }

  func testLateStartupReadCannotRestoreCancelledSession() async throws {
    let item = event
    let mode = profile
    let time = nine
    var initial: CheckedContinuation<[FocusEvent], Never>?
    let started = expectation(description: "First calendar read started")
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time },
      read: { _ in
        if initial != nil { return [] }
        return await withCheckedContinuation {
          initial = $0
          started.fulfill()
        }
      })
    let startup = Task { await monitor.refresh() }
    await fulfillment(of: [started], timeout: 2)
    let first = try XCTUnwrap(initial)
    await monitor.refresh()
    first.resume(returning: [item])
    await startup.value
    XCTAssertNil(monitor.current)
  }
}
