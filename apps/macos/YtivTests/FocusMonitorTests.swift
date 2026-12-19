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

  func testActiveSessionGrantsAndInterruptedHoldsDoNotCrossOccurrences() async {
    var item = event
    let mode = profile
    let time = nine
    var uptime: TimeInterval = 0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, uptime: { uptime }, read: { _ in [item] })
    await monitor.refresh()
    let site = AccessTarget.website("youtube.com")
    monitor.beginHold(site, reason: "查教学视频")
    uptime = 30
    XCTAssertTrue(monitor.completeHold())
    XCTAssertTrue(monitor.isAllowed(site))
    XCTAssertFalse(monitor.isAllowed(.website("music.youtube.com")))
    monitor.beginHold(.website("example.org"), reason: "资料")
    item = FocusEvent(
      id: "next", title: "下一次", notes: "#jp", calendarName: "练习",
      start: time, end: time.addingTimeInterval(500), isAllDay: false, isCancelled: false)
    await monitor.refresh()
    uptime = 100
    XCTAssertFalse(monitor.completeHold())
    XCTAssertFalse(monitor.isAllowed(site))
    XCTAssertTrue(monitor.grants.isEmpty)
  }

  func testEarlyFinishSkipsOnlyOneOccurrenceAndRestoresCoveredMode() async {
    var clock = nine
    var uptime: TimeInterval = 0
    let interview = profile
    var study = FocusProfile(name: "学习")
    study.calendars = ["练习"]
    let previous = FocusEvent(
      id: "study", title: "学习", notes: "", calendarName: "练习",
      start: nine.addingTimeInterval(-60), end: nine.addingTimeInterval(3600), isAllDay: false,
      isCancelled: false)
    let tomorrow = FocusEvent(
      id: "two", title: "模拟问答", notes: "#jp", calendarName: "练习",
      start: nine.addingTimeInterval(86400), end: nine.addingTimeInterval(89400), isAllDay: false,
      isCancelled: false)
    let input = [previous, event, tomorrow]
    let monitor = FocusMonitor(
      profiles: { [study, interview] }, now: { clock }, uptime: { uptime }, read: { _ in input })
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.event.id, "one")
    monitor.requestEnd(reason: "完成")
    uptime = 59
    await monitor.confirmEnd()
    XCTAssertEqual(monitor.current?.event.id, "one")
    uptime = 60
    XCTAssertEqual(monitor.current?.event.id, "one")
    await monitor.confirmEnd()
    XCTAssertEqual(monitor.current?.event.id, "study")
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, study.id)
    clock = tomorrow.start
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.event.id, "two")
  }

  func testGlobalDurationAcrossModesAndStaleEndConfirmation() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    let library = ProfileLibrary(url: url)
    let original = profile
    var other = FocusProfile(name: "阅读")
    other.tags = ["#read"]
    other.applicationMode = .block
    other.appIDs = ["io.mpv"]
    library.save(original)
    library.save(other)
    library.setAccessMinutes(5)
    let time = nine
    var item = event
    var elapsed: TimeInterval = 0
    let monitor = FocusMonitor(
      profiles: { library.profiles }, now: { time },
      uptime: { elapsed }, accessMinutes: { library.accessMinutes }, read: { _ in [item] })
    let site = AccessTarget.website("example.org")
    let player = AccessTarget.application("io.mpv")
    let reason = "private-" + UUID().uuidString
    await monitor.refresh()
    monitor.beginHold(site, reason: reason)
    elapsed = 30
    XCTAssertTrue(monitor.completeHold())
    XCTAssertEqual(monitor.grantSeconds(site), 300)
    monitor.requestEnd(reason: reason)
    item.notes = "#read"
    await monitor.refresh()
    elapsed = 100
    await monitor.confirmEnd()
    XCTAssertEqual(monitor.current?.profile.id, other.id)
    XCTAssertTrue(monitor.grants.isEmpty)
    monitor.beginHold(player, reason: reason)
    elapsed = 130
    XCTAssertTrue(monitor.completeHold())
    XCTAssertEqual(monitor.grantSeconds(player), 300)
    library.setAccessMinutes(10)
    elapsed = 429
    XCTAssertTrue(monitor.isAllowed(player))
    elapsed = 430
    XCTAssertFalse(monitor.isAllowed(player))
    await monitor.refresh()
    XCTAssertTrue(monitor.grants.isEmpty)
    let data = try Data(contentsOf: url)
    XCTAssertNil(data.range(of: Data(reason.utf8)))
    XCTAssertEqual(try SettingsFile(url: url).load().profiles, [original, other])
  }
}
