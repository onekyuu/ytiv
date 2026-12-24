import AppKit
import EventKit
import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class CalendarRefreshTests: XCTestCase {
  func testClockCorrectionCannotExtendOfflineDeadline() async throws {
    var wall = base
    var tick = 0.0
    var mode = FocusProfile(name: "学习")
    mode.tags = ["#focus"]
    mode.websiteMode = .block
    mode.domains = ["video.test"]
    let event = item("one", -1800)
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { wall }, uptime: { tick }, read: { _ in [event] })
    monitor.calendarSource = { .google }
    await monitor.refresh()
    wall = base.addingTimeInterval(-120)
    tick = 500
    monitor.tick()
    XCTAssertEqual(try chromeEnd(monitor), 1_799_999_980_000)
    tick = 601
    monitor.tick()
    XCTAssertNil(monitor.current)
    XCTAssertNil(try chromeEnd(monitor))
    monitor.stop()
  }

  func testStaleCloudResultAfterSwitchBackCannotRestoreSession() async throws {
    var delayed: CheckedContinuation<[FocusEvent], Never>?
    let started = expectation(description: "old request started")
    let monitor = monitor { _ in
      self.reads += 1
      guard self.reads == 1 else { return [] }
      return await withCheckedContinuation {
        delayed = $0
        started.fulfill()
      }
    }
    defer { monitor.stop() }
    let first = Task { await monitor.refresh() }
    await fulfillment(of: [started], timeout: 2)
    monitor.sourceChanged()
    monitor.sourceChanged()
    delayed?.resume(returning: [item("old")])
    await first.value
    XCTAssertNil(monitor.current)
    XCTAssertNil(monitor.websiteSession)
  }

  func testCalDAVFailureAcrossEndPreservesReminderAndCelebration() async {
    let cases: [(error: Error, response: Double, reminders: Int, celebrations: Int)] = [
      (CalendarAPIError.http(503), 61.1, 1, 1),
      (URLError(.timedOut), 61.1, 1, 1),
      (CalendarAPIError.incomplete, 61.1, 1, 1),
      (CalendarAPIError.limited(120), 67, 1, 0),
      (CalendarCredentialError.reconnectRequired, 61.1, 0, 0),
      (CalendarAPIError.missingResource, 61.1, 0, 0),
    ]
    for sample in cases {
      elapsed = 0
      let monitor = monitor { _ in
        if self.elapsed == 0 { return [self.item("first", 0, 61), self.item("later", 61, 120)] }
        // The response arrives after the deadline but before the next timer tick.
        self.elapsed = sample.response
        throw sample.error
      }
      monitor.calendarSource = { .caldav }
      var reminders = 0
      var celebrations = 0
      monitor.onFocusEnd = { _, next in
        XCTAssertNil(next)
        reminders += 1
      }
      monitor.onCelebrate = { celebrations += 1 }
      await monitor.refresh()
      XCTAssertEqual(monitor.current?.event.id, "first")
      elapsed = 60.5
      await monitor.refresh()
      monitor.tick()
      XCTAssertNil(monitor.current, "刷新失败不能启动旧快照中的下一项")
      XCTAssertEqual(reminders, sample.reminders, String(describing: sample.error))
      XCTAssertEqual(celebrations, sample.celebrations, String(describing: sample.error))
      monitor.stop()
    }
  }

  func testExpiryDuringSlowPollStillReleasesAtOriginalEnd() async throws {
    events = [item("short", 0, 90), item("after", 90, 180)]
    let monitor = monitor()
    await monitor.refresh()
    elapsed = 60
    failure = CalendarAPIError.limited(120)
    await monitor.refresh()
    XCTAssertEqual(monitor.temporaryEnd, base.addingTimeInterval(90))
    elapsed = 90
    monitor.tick()
    XCTAssertNil(monitor.current)
    XCTAssertNil(try chromeEnd(monitor))
    elapsed = 70
    monitor.tick()
    XCTAssertNil(monitor.current, "A stale occurrence cannot resume after losing focus")
  }
  func testStatusSeparatesEmptyFailureAndReconnectWithoutErasingLastSuccess() async {
    let monitor = monitor()
    await monitor.refresh()
    XCTAssertEqual(monitor.lastSuccess, base)
    XCTAssertTrue(monitor.refreshSummary.contains("没有定时日程"))
    elapsed = 10
    failure = URLError(.notConnectedToInternet)
    await monitor.refresh()
    XCTAssertNotNil(monitor.retryAt)
    XCTAssertEqual(monitor.lastSuccess, base)
    XCTAssertTrue(monitor.refreshSummary.contains("刷新失败"))
    elapsed = 45
    failure = CalendarCredentialError.reconnectRequired
    await monitor.refresh()
    XCTAssertNil(monitor.retryAt)
    XCTAssertTrue(monitor.refreshSummary.contains("重新连接"))
    XCTAssertEqual(monitor.lastSuccess, base)
  }
  func testServerWaitAndMonotonicSleepExpiry() async {
    let monitor = monitor()
    events = [item("one")]
    await monitor.refresh()
    elapsed = 100
    failure = CalendarAPIError.limited(800)
    await monitor.refresh()
    XCTAssertEqual(monitor.temporaryEnd, base.addingTimeInterval(600))
    elapsed = 700
    monitor.tick()
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(reads, 2)
    elapsed = 900
    failure = nil
    await monitor.refresh()
    XCTAssertEqual(reads, 3)
    XCTAssertEqual(monitor.current?.event.id, "one")
  }
  func testManualRefreshRespectsBackoffAndRecoveryResetsIt() async {
    let monitor = monitor()
    events = [item("one")]
    await monitor.refresh()
    failure = CalendarAPIError.http(503)
    elapsed = 1
    await monitor.refresh()
    elapsed = 29
    await monitor.refresh()
    XCTAssertEqual(reads, 2)
    elapsed = 36
    await monitor.refresh()
    XCTAssertEqual(reads, 3)
    elapsed = 90
    await monitor.refresh()
    XCTAssertEqual(reads, 3)
    elapsed = 104
    failure = nil
    await monitor.refresh()
    XCTAssertEqual(reads, 4)
    XCTAssertFalse(monitor.readFailed)
    failure = URLError(.timedOut)
    await monitor.refresh()
    elapsed = 139
    await monitor.refresh()
    XCTAssertEqual(reads, 6)
  }

  func testEmptyIsSuccessAndRevocationImmediatelyDropsRestrictions() async throws {
    let monitor = monitor()
    events = [item("current")]
    await monitor.refresh()
    events = []
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    XCTAssertFalse(monitor.readFailed)
    events = [item("current")]
    await monitor.refresh()
    failure = CalendarCredentialError.reconnectRequired
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    XCTAssertNil(try chromeEnd(monitor))
    await monitor.refresh()
    XCTAssertEqual(reads, 4)
  }
  private func chromeEnd(_ monitor: FocusMonitor) throws -> Int64? {
    let data = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    let reply = try XCTUnwrap(ChromeSession(monitor: monitor).reply(to: data))
    let message = try XCTUnwrap(JSONSerialization.jsonObject(with: reply) as? [String: Any])
    return message["endMs"] as? Int64
  }

  func testOfflineRetentionExpiresWithChromeAndNeverStartsStaleEvents() async throws {
    events = [item("first"), item("later", 360)]
    let monitor = monitor()
    await monitor.refresh()
    XCTAssertEqual(try chromeEnd(monitor), 1_800_000_600_000)
    elapsed = 300
    failure = URLError(.notConnectedToInternet)
    await monitor.refresh()
    XCTAssertTrue(monitor.readFailed)
    XCTAssertEqual(monitor.current?.event.id, "first")
    elapsed = 360
    monitor.tick()
    XCTAssertEqual(monitor.current?.event.id, "first")
    XCTAssertEqual(try chromeEnd(monitor), 1_800_000_600_000)
    elapsed = 601
    monitor.tick()
    XCTAssertNil(monitor.current)
    XCTAssertNil(try chromeEnd(monitor))
    XCTAssertTrue(monitor.isAllowed(.application("video")))
    monitor.stop()
  }
  func testPollIntervalBySource() async {
    for (source, interval) in [(CalendarSource.caldav, 60.0), (.google, 300.0)] {
      elapsed = 0
      reads = 0
      let polled = expectation(description: source.rawValue)
      let monitor = monitor { _ in
        self.reads += 1
        if self.reads == 2 { polled.fulfill() }
        return []
      }
      monitor.calendarSource = { source }
      await monitor.refresh()
      elapsed = interval - 1
      monitor.tick()
      await Task.yield()
      XCTAssertEqual(reads, 1)
      elapsed = interval
      monitor.tick()
      await fulfillment(of: [polled], timeout: 2)
      XCTAssertEqual(reads, 2)
      monitor.stop()
    }
  }

  func testCloudBoundaryDuringSlowReadUsesKnownEventsWithoutRestartingIO() async throws {
    let initial = [item("first", 0, 310), item("next", 310, 420), item("later", 450, 520)]
    var resume: CheckedContinuation<[FocusEvent], Never>?
    let started = expectation(description: "scheduled poll started")
    let monitor = monitor { _ in
      self.reads += 1
      if self.reads == 2 {
        return await withCheckedContinuation {
          resume = $0
          started.fulfill()
        }
      }
      return initial
    }
    defer { monitor.stop() }
    await monitor.refresh()
    elapsed = 300
    monitor.tick()
    await fulfillment(of: [started], timeout: 2)
    elapsed = 310
    monitor.tick()
    XCTAssertEqual(monitor.current?.event.id, "next")
    XCTAssertFalse(monitor.isAllowed(.application("video")))
    elapsed = 425
    monitor.tick()
    XCTAssertNil(monitor.current)
    elapsed = 450
    monitor.tick()
    XCTAssertEqual(monitor.websiteSession?.event.id, "later")
    XCTAssertEqual(reads, 2)
    resume?.resume(returning: initial)
  }
  private let base = Date(timeIntervalSince1970: 1_800_000_000)
  private var elapsed: TimeInterval = 0
  private var reads = 0
  private var failure: Error?
  private var events: [FocusEvent] = []
  private var now: Date { base.addingTimeInterval(elapsed) }

  private func item(_ id: String, _ from: Double = 0, _ to: Double = 3600) -> FocusEvent {
    FocusEvent(
      id: id, title: "private #focus", notes: "secret", calendarName: "课表",
      start: base.addingTimeInterval(from), end: base.addingTimeInterval(to),
      isAllDay: false, isCancelled: false)
  }

  private func monitor(read: ((Date) async throws -> [FocusEvent])? = nil) -> FocusMonitor {
    var profile = FocusProfile(name: "学习")
    profile.tags = ["#focus"]
    profile.websiteMode = .block
    profile.domains = ["video.test"]
    profile.applicationMode = .block
    profile.appIDs = ["video"]
    let monitor = FocusMonitor(
      profiles: { [profile] }, now: { self.now },
      uptime: { self.elapsed }, chromeRunning: { false },
      read: read ?? { _ in
        self.reads += 1
        if let failure = self.failure { throw failure }
        return self.events
      })
    monitor.calendarSource = { .google }
    return monitor
  }

  func testDisabledThenReenabledInvalidatesOldInputEvenForSameSource() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sources = CalendarSources(directory: dir)
    sources.setEnabled(true)
    var changes = 0
    sources.selectionChanged = { changes += 1 }
    sources.setEnabled(false)
    sources.setEnabled(true)
    XCTAssertEqual(changes, 2)
    XCTAssertEqual(CalendarSources(directory: dir).activeSource, .apple)
  }

  func testCloudIgnoresEventKitNoticesButRespondsToWake() async {
    let monitor = monitor()
    await monitor.start()
    defer { monitor.stop() }
    NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
    try? await Task.sleep(for: .milliseconds(100))
    XCTAssertEqual(reads, 1)
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    try? await Task.sleep(for: .milliseconds(120))
    XCTAssertEqual(reads, 2)
    for (index, name) in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange]
      .enumerated()
    {
      NotificationCenter.default.post(name: name, object: nil)
      try? await Task.sleep(for: .milliseconds(120))
      XCTAssertEqual(reads, index + 3)
    }
  }

  func testSwitchImmediatelyClearsRulesAndPendingException() async throws {
    let monitor = monitor()
    defer { monitor.stop() }
    events = [item("same")]
    await monitor.refresh()
    monitor.beginHold(.application("video"), reason: "work")
    elapsed = 30
    XCTAssertTrue(monitor.completeHold())
    monitor.beginHold(.website("video.test"), reason: "work")
    monitor.sourceChanged()
    XCTAssertNil(monitor.current)
    XCTAssertTrue(monitor.grants.isEmpty)
    XCTAssertEqual(monitor.secondsLeft, 0)
    XCTAssertNil(monitor.websiteSession)
    XCTAssertTrue(monitor.isAllowed(.application("video")))
  }
}
