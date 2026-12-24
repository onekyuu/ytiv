import FocusCore
import UserNotifications
import WebKit
import XCTest

@testable import Ytiv

@MainActor
final class FocusReminderTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private var profiles: [FocusProfile] {
    ["学习", "练习"].map { name in
      var profile = FocusProfile(name: name)
      profile.calendars = [name]
      return profile
    }
  }

  private func event(_ name: String, at offset: TimeInterval = 0) -> FocusEvent {
    FocusEvent(
      id: "event-\(offset)", title: "合成标题", notes: "备注", calendarName: name,
      start: start.addingTimeInterval(offset), end: start.addingTimeInterval(offset + 60),
      isAllDay: false, isCancelled: false)
  }

  func testCelebrateOnlyFreshIdleCompletion() async {
    let modes = profiles
    for (delay, expected) in [(0.0, 1), (5.0, 1), (5.1, 0), (300.0, 0)] {
      var time = start
      let item = event("学习")
      let monitor = FocusMonitor(profiles: { modes }, now: { time }, read: { _ in [item] })
      var celebrations = 0
      monitor.onCelebrate = { celebrations += 1 }
      await monitor.refresh()
      time = item.end.addingTimeInterval(delay)
      await monitor.refresh()
      await monitor.refresh()
      XCTAssertEqual(celebrations, expected, "延迟 \(delay) 秒")
    }
  }

  func testSharedReminderTimeline() async throws {
    struct Case: Decodable {
      let id: String
      let at: TimeInterval
      let next: String?
      let expected: [String]
    }
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(forResource: "focus-reminders", withExtension: "json"))
    let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    XCTAssertEqual(cases.count, 7)
    for sample in cases {
      var time = start
      var items = [event("学习")]
      if let next = sample.next { items.append(event(next, at: sample.at)) }
      let modes = profiles
      let monitor = FocusMonitor(profiles: { modes }, now: { time }, read: { _ in items })
      var notices: [String] = []
      var celebrations = 0
      monitor.onCelebrate = { celebrations += 1 }
      monitor.onFocusEnd = { name, next in notices += [name, next].compactMap { $0 } }
      await monitor.refresh()
      XCTAssertTrue(notices.isEmpty)
      time = start.addingTimeInterval(sample.at)
      await monitor.refresh()
      await monitor.refresh()
      XCTAssertEqual(notices, sample.expected, sample.id)
      XCTAssertEqual(celebrations, sample.id == "end" ? 1 : 0, sample.id)
    }
  }

  func testEditedDeadlineAndClockRollbackNotifyOnce() async {
    let modes = profiles
    var time = start
    var item = event("学习")
    let monitor = FocusMonitor(profiles: { modes }, now: { time }, read: { _ in [item] })
    var notices = [String]()
    monitor.onFocusEnd = { name, _ in notices.append(name) }
    await monitor.refresh()
    item.end = start.addingTimeInterval(120)
    await monitor.refresh()
    time = start.addingTimeInterval(60)
    await monitor.refresh()
    XCTAssertTrue(notices.isEmpty)
    for instant in [item.end, start, item.end] {
      time = instant
      await monitor.refresh()
    }
    XCTAssertEqual(notices, ["学习"])
  }

  func testCloudLeaseExpiredBeforeEndDuringSleep() async {
    let modes = profiles
    var item = event("学习")
    item.end = start.addingTimeInterval(660)
    var time = start
    let monitor = FocusMonitor(profiles: { modes }, now: { time }, read: { _ in [item] })
    monitor.calendarSource = { .google }
    monitor.onFocusEnd = { _, _ in XCTFail("过期缓存不能触发完成") }
    await monitor.refresh()
    time = item.end.addingTimeInterval(1)
    await monitor.refresh()
    XCTAssertNil(monitor.current)
  }

  func testCancelledRevokedAndEarlyFinishStaySilent() async {
    let modes = profiles
    var item = event("学习")
    var time = start
    var tick = 0.0
    var access = CalendarAccess.granted
    let monitor = FocusMonitor(
      profiles: { modes }, now: { time }, uptime: { tick },
      access: { access }, read: { _ in [item] })
    monitor.onFocusEnd = { _, _ in XCTFail("非自然结束") }
    monitor.onCelebrate = { XCTFail("非自然结束不应撒花") }
    await monitor.refresh()
    item.isCancelled = true
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    item.isCancelled = false
    await monitor.refresh()
    access = .denied
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    access = .granted
    await monitor.refresh()
    monitor.requestEnd(reason: "测试")
    tick = 61
    await monitor.confirmEnd()
    XCTAssertNil(monitor.current)
    time = item.end
    await monitor.refresh()
  }

  func testCelebrationPreferencesAreIndependentOfNotifications() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func settings() -> FocusNotifications {
      FocusNotifications(defaults: defaults, authorize: { false }, deliver: { _ in XCTFail() })
    }
    let reminders = settings()
    reminders.enabled = false
    XCTAssertTrue(reminders.shouldCelebrate(reduceMotion: false))
    XCTAssertFalse(reminders.shouldCelebrate(reduceMotion: true))
    reminders.confettiEnabled = false
    XCTAssertFalse(settings().shouldCelebrate(reduceMotion: false))
  }

  func testConfettiPreviewDrawsAndDismisses() async throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["YTIV_CONFETTI_TEST"] == "1")
    try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    let keyWindow = NSApp.keyWindow
    let settings = FocusNotifications.forApplication()
    settings.confettiEnabled = false
    settings.celebration.play()
    defer { settings.celebration.stop() }
    let panel = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.contentView is WKWebView })
    XCTAssertEqual(panel.frame, panel.screen?.frame)
    XCTAssertTrue(panel.ignoresMouseEvents)
    XCTAssertFalse(panel.isOpaque)
    XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
    XCTAssertTrue(NSApp.keyWindow === keyWindow)
    let view = try XCTUnwrap(panel.contentView as? WKWebView)
    let deadline = ContinuousClock.now + .seconds(3)
    while view.isLoading && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(25))
    }
    let painted = try await view.callAsyncJavaScript(
      """
      const canvas = document.querySelector("canvas");
      if (!canvas || canvas.width !== innerWidth || canvas.height !== innerHeight) return false;
      for (let frame = 0; frame < 18; frame++) await new Promise(requestAnimationFrame);
      const pixels = canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height);
      return pixels.data.some(value => value > 0);
      """, contentWorld: .page)
    XCTAssertEqual(painted as? Bool, true)
    let configuration = WKSnapshotConfiguration()
    configuration.snapshotWidth = 480
    let snapshot = try await view.takeSnapshot(configuration: configuration)
    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(snapshot.tiffRepresentation)))
    XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 0)
    let attachment = XCTAttachment(image: snapshot)
    attachment.lifetime = .keepAlways
    add(attachment)
    let end = ContinuousClock.now + .seconds(7)
    while panel.isVisible && ContinuousClock.now < end {
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTAssertFalse(panel.isVisible)
  }

  func testNotificationPreferencesAndContent() async throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var requests: [UNNotificationRequest] = []
    func makeSettings() -> FocusNotifications {
      FocusNotifications(
        defaults: defaults, authorize: { true }, deliver: { requests.append($0) })
    }
    let settings = makeSettings()
    await settings.notify(ended: "学习", next: "练习")
    let first = try XCTUnwrap(requests.first?.content)
    XCTAssertEqual(first.title, "专注切换")
    XCTAssertEqual(first.body, "「学习」已结束，已进入「练习」。")
    XCTAssertNotNil(first.sound)
    settings.sound = false
    await settings.notify(ended: "学习", next: "学习")
    XCTAssertEqual(requests.last?.content.body, "上一项已完成，继续「学习」。")
    settings.switches = false
    await makeSettings().notify(ended: "学习", next: "练习")
    XCTAssertEqual(requests.count, 2)
    await makeSettings().notify(ended: "学习", next: nil)
    XCTAssertEqual(requests.last?.content.title, "专注结束")
    XCTAssertNil(requests.last?.content.sound)
    settings.enabled = false
    await makeSettings().notify(ended: "学习", next: nil)
    XCTAssertEqual(requests.count, 3)
    await makeSettings().sendTest()
    XCTAssertEqual(requests.last?.content.title, "Ytiv 测试通知")
  }

  func testNotificationDenialAndDeliveryFailure() async {
    let denied = FocusNotifications(
      defaults: .standard, authorize: { false }, deliver: { _ in XCTFail("未授权") })
    await denied.sendTest()
    XCTAssertTrue(denied.issue?.contains("系统设置") == true)
    let failed = FocusNotifications(
      defaults: .standard, authorize: { true },
      deliver: { _ in throw CocoaError(.fileWriteUnknown) })
    await failed.sendTest()
    XCTAssertNotNil(failed.issue)
  }
}
