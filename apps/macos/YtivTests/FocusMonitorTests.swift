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

  func testManualSubmissionRechecksLatestCalendar() async {
    let mode = profile
    var tick = 0.0
    var calendar = [FocusEvent]()
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { self.nine.addingTimeInterval(tick) },
      uptime: { tick }, read: { _ in calendar })
    await monitor.refresh()
    var meeting = event
    meeting.start = nine.addingTimeInterval(120)
    calendar = [meeting]
    await monitor.refresh()
    XCTAssertEqual(
      monitor.planManual(mode, start: nil, minutes: 3),
      "该时段与已有日历专注冲突，请调整开始时间或时长")
    XCTAssertNil(monitor.manual)
    XCTAssertNil(monitor.planManual(mode, start: nil, minutes: 2))
    tick = 120
    monitor.tick()
    XCTAssertEqual(monitor.current?.event.id, meeting.id)
    XCTAssertNotNil(monitor.planManual(mode, start: meeting.end, minutes: 10))
    XCTAssertNil(monitor.manual)
    monitor.stop()
  }

  func testManualYieldsToCalendarAndResumesWithoutGrant() async throws {
    let mode = profile
    var tick = 0.0
    var calendar = [FocusEvent]()
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { self.nine.addingTimeInterval(tick) },
      uptime: { tick }, chromeRunning: { false }, read: { _ in calendar })
    monitor.calendarSource = { .google }
    monitor.edge.enabled = true
    let browser = ChromeSession(monitor: monitor)
    func assertDeadline(_ seconds: Double) throws {
      for marker in ["", ",\"browser\":\"edge\""] {
        let message = "{\"type\":\"sync\",\"v\":1,\"incognito\":false\(marker)}"
        let reply = try XCTUnwrap(browser.reply(to: Data(message.utf8)))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
        XCTAssertEqual(fields["endMs"] as? Int, Int((nine.timeIntervalSince1970 + seconds) * 1000))
      }
    }
    var notices = 0
    var celebrations = 0
    monitor.onCelebrate = { celebrations += 1 }
    monitor.onFocusEnd = { _, _ in notices += 1 }
    await monitor.refresh()
    XCTAssertNil(monitor.planManual(mode, start: nil, minutes: 25))
    let target = AccessTarget.website("video.test")
    monitor.beginHold(target, reason: "test")
    tick = 30
    XCTAssertTrue(monitor.completeHold())
    var meeting = event
    meeting.start = nine.addingTimeInterval(60)
    meeting.end = nine.addingTimeInterval(120)
    calendar = [meeting]
    await monitor.refresh()
    XCTAssertEqual(monitor.restrictionEnd(try XCTUnwrap(monitor.current).event), meeting.start)
    try assertDeadline(60)
    tick = 60
    monitor.tick()
    XCTAssertEqual(monitor.current?.event.id, "one")
    XCTAssertEqual(notices, 0)
    try assertDeadline(120)
    monitor.cancelManualReservation()
    XCTAssertNotNil(monitor.manual)
    XCTAssertFalse(monitor.isAllowed(target))
    tick = 120
    monitor.tick()
    XCTAssertTrue(monitor.isManual)
    XCTAssertFalse(monitor.isAllowed(target))
    XCTAssertEqual(monitor.remaining, 1380)
    try assertDeadline(1500)
    XCTAssertEqual(notices, 1)
    XCTAssertEqual(celebrations, 0)
    tick = 700
    monitor.tick()
    XCTAssertTrue(monitor.isManual)
    XCTAssertFalse(monitor.isAllowed(target))
    tick = 1500
    monitor.tick()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(notices, 2)
    XCTAssertEqual(celebrations, 1)
    monitor.stop()
  }

  func testManualWorksWithoutCalendarAndSurvivesDisconnect() async throws {
    let mode = profile
    var tick = 0.0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { self.nine.addingTimeInterval(tick) },
      uptime: { tick }, access: { .disabled },
      read: { _ in
        XCTFail()
        return []
      })
    monitor.calendarSource = { nil }
    XCTAssertNil(monitor.planManual(mode, start: nine.addingTimeInterval(60), minutes: 25))
    XCTAssertNil(monitor.current)
    tick = 60
    monitor.tick()
    XCTAssertTrue(monitor.isManual)
    XCTAssertFalse(monitor.isAllowed(.website("video.test")))
    let reply = ChromeSession(monitor: monitor).reply(
      to: Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8))
    let json = try JSONSerialization.jsonObject(with: XCTUnwrap(reply)) as? [String: Any]
    XCTAssertEqual(json?["endMs"] as? Int, 33_960_000)
    monitor.sourceChanged()
    XCTAssertTrue(monitor.isManual)
    monitor.requestEnd(reason: "test")
    tick += 60
    await monitor.confirmEnd()
    XCTAssertNil(monitor.manual)
    XCTAssertNil(monitor.current)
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

  func testPermissionRequestStartsMatchingAndRevocationImmediatelyClearsFocus() async throws {
    let item = event
    let mode = profile
    let time = nine
    var permission = CalendarAccess.needsAuthorization
    let fetched = expectation(description: "Read after granting permission")
    var reads = 0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, access: { permission },
      requestAccess: {
        permission = .granted
        return true
      },
      read: { _ in
        reads += 1
        fetched.fulfill()
        return [item]
      })
    defer { monitor.stop() }
    await monitor.refresh()
    XCTAssertEqual(reads, 0)
    let granted = try await monitor.requestCalendarAccess()
    XCTAssertTrue(granted)
    XCTAssertEqual(monitor.access, .granted)
    await fulfillment(of: [fetched], timeout: 2)
    XCTAssertEqual(monitor.current?.profile.id, mode.id)
    permission = .denied
    monitor.synchronizeCalendarAccess()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(monitor.access, .denied)
    XCTAssertEqual(reads, 1)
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

  func testEarlyFinishSkipsOnlyOneOccurrenceAndRestoresCoveredMode() async throws {
    var clock = nine
    var uptime: TimeInterval = 0
    var interview = profile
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
    var today = event
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    let library = ProfileLibrary(url: url)
    library.save(study)
    library.save(interview)
    let monitor = FocusMonitor(
      profiles: { library.profiles }, now: { clock }, uptime: { uptime },
      chromeRunning: { false }, read: { _ in [previous, today, tomorrow] })
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.event.id, "one")
    library.edit(interview)
    interview.domains = ["example.org"]
    library.save(interview)
    today.end = nine.addingTimeInterval(3300)
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.domains, ["chatgpt.com"])
    XCTAssertEqual(monitor.remaining, 3300)
    monitor.beginHold(.website("youtube.com"), reason: "教学")
    uptime = 30
    XCTAssertTrue(monitor.completeHold())
    XCTAssertEqual(monitor.grantSeconds(.website("youtube.com")), 180)
    monitor.requestEnd(reason: "完成")
    uptime = 89
    await monitor.confirmEnd()
    XCTAssertEqual(monitor.current?.event.id, "one")
    uptime = 90
    XCTAssertEqual(monitor.current?.event.id, "one")
    await monitor.confirmEnd()
    XCTAssertEqual(monitor.current?.event.id, "study")
    XCTAssertTrue(monitor.grants.isEmpty)
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, study.id)
    clock = tomorrow.start
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.event.id, "two")
    XCTAssertEqual(monitor.current?.profile.domains, ["example.org"])
  }

  func testEarlyEndHandsOffToCoveredRulesWhileCalendarIsRefreshing() async throws {
    for offset in [-60.0, 45.0] {
      try await verifyEarlyEndHandoff(coveredStart: offset)
    }
  }

  private func verifyEarlyEndHandoff(coveredStart: TimeInterval) async throws {
    let base = nine
    var elapsed = 0.0
    var reading = FocusProfile(name: "阅读")
    reading.calendars = ["练习"]
    reading.applicationMode = .block
    reading.appIDs = ["test.video"]
    reading.websiteMode = .block
    reading.domains = ["youtube.com"]
    let interview = profile
    let covered = FocusEvent(
      id: "reading", title: "阅读", notes: "", calendarName: "练习",
      start: base.addingTimeInterval(coveredStart), end: base.addingTimeInterval(4000),
      isAllDay: false, isCancelled: false)
    let events = [covered, event]
    var delayed: CheckedContinuation<[FocusEvent], Never>?
    let started = expectation(description: "Refreshing after confirmation")
    let monitor = FocusMonitor(
      profiles: { [reading, interview] },
      now: { base.addingTimeInterval(elapsed) }, uptime: { elapsed }, chromeRunning: { false },
      read: { _ in
        guard elapsed >= 90 else { return events }
        return await withCheckedContinuation {
          delayed = $0
          started.fulfill()
        }
      })
    let chrome = ChromeSession(monitor: monitor)
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, interview.id)
    monitor.beginHold(.website("youtube.com"), reason: "课程")
    elapsed = 30
    XCTAssertTrue(monitor.completeHold())
    XCTAssertTrue(monitor.isAllowed(.website("youtube.com")))
    _ = chrome.reply(to: sync)
    monitor.requestEnd(reason: "结束面试")
    elapsed = 90
    let ending = Task { await monitor.confirmEnd() }
    await fulfillment(of: [started], timeout: 3)
    let duringRead = chrome.reply(to: sync)
    let resumed = monitor.current?.profile.id
    let appAllowed = monitor.isAllowed(.application("test.video"))
    delayed?.resume(returning: events)
    await ending.value
    XCTAssertEqual(resumed, reading.id)
    XCTAssertFalse(appAllowed)
    let reply = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: XCTUnwrap(duringRead)) as? [String: Any])
    XCTAssertEqual(reply["name"] as? String, "阅读")
    XCTAssertEqual(reply["grants"] as? [String: Int], [:])
    XCTAssertEqual(monitor.current?.profile.id, reading.id)
  }

  func testMissingExtensionDoesNotGetAnotherGracePeriodAtAdjacentBoundary() async throws {
    let base = nine
    let interview = profile
    var first = event
    first.end = base.addingTimeInterval(30)
    let next = FocusEvent(
      id: "next", title: "#jp", notes: "", calendarName: "练习",
      start: first.end, end: base.addingTimeInterval(90), isAllDay: false, isCancelled: false)
    var elapsed = 0.0
    var permission = CalendarAccess.granted
    var pending: CheckedContinuation<[FocusEvent], Never>?
    let started = expectation(description: "Waiting for the calendar at the shared boundary")
    var delayNext = true
    let monitor = FocusMonitor(
      profiles: { [interview] }, now: { base.addingTimeInterval(elapsed) },
      uptime: { elapsed }, chromeRunning: { true }, access: { permission },
      read: { _ in
        guard delayNext && elapsed == 30 else { return [first, next] }
        delayNext = false
        return await withCheckedContinuation {
          pending = $0
          started.fulfill()
        }
      })
    let chrome = AccessTarget.application("com.google.Chrome")
    await monitor.start()
    defer { monitor.stop() }
    XCTAssertTrue(monitor.isAllowed(chrome))
    elapsed = 11
    await monitor.refresh()
    XCTAssertFalse(monitor.isAllowed(chrome))
    elapsed = 30
    await fulfillment(of: [started], timeout: 3)
    let allowedWhileWaiting = monitor.isAllowed(chrome)
    let boundaryMode = monitor.websiteSession?.event.id
    pending?.resume(returning: [first, next])
    await Task.yield()
    XCTAssertFalse(allowedWhileWaiting)
    XCTAssertEqual(boundaryMode, "next")
    XCTAssertEqual(monitor.current?.event.id, "next")
    XCTAssertFalse(
      monitor.isAllowed(chrome), "Website protection was continuous across the boundary")
    permission = .denied
    await monitor.refresh()
    XCTAssertTrue(monitor.isAllowed(chrome))
    XCTAssertFalse(monitor.chromeDisconnected)
    permission = .granted
    await monitor.refresh()
    XCTAssertTrue(
      monitor.isAllowed(chrome), "After a real interruption a new connection gets its grace period")
  }

  func testShortOverrideInvalidatesHoldAndWebsiteRequestEvenBetweenSyncs() async throws {
    let start = nine
    let item = event
    let interview = profile
    var priority = FocusProfile(name: "听力")
    priority.tags = ["#audio"]
    priority.websiteMode = .block
    priority.domains = ["youtube.com"]
    let override = FocusEvent(
      id: "audio", title: "#audio", notes: "", calendarName: "练习",
      start: start.addingTimeInterval(29), end: start.addingTimeInterval(29.5),
      isAllDay: false, isCancelled: false)
    var elapsed = 0.0
    let monitor = FocusMonitor(
      profiles: { [interview, priority] },
      now: { start.addingTimeInterval(elapsed) }, uptime: { elapsed }, chromeRunning: { false },
      read: { _ in [item, override] })
    let chrome = ChromeSession(monitor: monitor, instance: "client-A")
    var targets = [String]()
    chrome.showUnlock = { targets.append($0) }
    let sync = Data(#"{"v":1,"type":"sync","incognito":false}"#.utf8)
    let request = Data(
      #"{"v":1,"type":"unlock","instance":"client-A","revision":1,"host":"youtube.com"}"#.utf8)
    await monitor.refresh()
    _ = chrome.reply(to: sync)
    monitor.beginHold(.website("youtube.com"), reason: "课程")
    elapsed = 29
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, priority.id)
    elapsed = 30
    await monitor.refresh()
    XCTAssertEqual(monitor.current?.profile.id, interview.id)
    XCTAssertFalse(monitor.completeHold())
    _ = chrome.reply(to: request)
    XCTAssertTrue(
      targets.isEmpty, "An old request must not reopen the unlock sheet after a mode change")
    let data = try XCTUnwrap(chrome.reply(to: sync))
    let state = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertGreaterThan(try XCTUnwrap(state["revision"] as? Int), 1)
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
