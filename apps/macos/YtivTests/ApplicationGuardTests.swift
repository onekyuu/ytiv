import AppKit
import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class ApplicationGuardTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 32_400)
  private var event: FocusEvent {
    FocusEvent(
      id: "one", title: "练习 #jp", notes: "", calendarName: "学习", start: start,
      end: start.addingTimeInterval(1800), isAllDay: false, isCancelled: false)
  }

  private var profile: FocusProfile {
    var mode = FocusProfile(name: "面试")
    mode.tags = ["#jp"]
    mode.applicationMode = .allow
    mode.appIDs = ["md.obsidian"]
    return mode
  }

  func testZeroDurationCalendarEntryDoesNotBlockUntilEndIsExtended() async {
    let weChat = "com.tencent.xinWeChat"
    var mode = FocusProfile(name: "test")
    mode.calendars = ["test"]
    mode.applicationMode = .block
    mode.appIDs = [weChat]
    let beginning = Date(timeIntervalSince1970: 14 * 3600 + 30 * 60)
    var now = beginning
    var item = FocusEvent(
      id: "one", title: "test", notes: "", calendarName: "test", start: beginning,
      end: beginning, isAllDay: false, isCancelled: false)
    let monitor = FocusMonitor(profiles: { [mode] }, now: { now }, read: { _ in [item] })
    let workspace = Workspace()
    workspace.activeID = weChat
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    guardApps.start()
    defer { guardApps.stop() }
    await monitor.refresh()
    XCTAssertNil(monitor.current)
    now = beginning.addingTimeInterval(60)
    await monitor.refresh()
    await settle()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(workspace.activeID, weChat)

    item.end = beginning.addingTimeInterval(30 * 60)
    await monitor.refresh()
    await settle()
    XCTAssertEqual(monitor.current?.profile.id, mode.id)
    XCTAssertEqual(monitor.remaining, 29 * 60)
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(guardApps.interruption?.id, weChat)

    now = item.end
    await monitor.refresh()
    workspace.activate(weChat)
    await settle()
    XCTAssertNil(monitor.current)
    XCTAssertEqual(workspace.activeID, weChat)
  }

  func testFocusStartAndReactivationCutAwayOnlyRestrictedApp() async {
    let mode = profile
    let time = start
    var events: [FocusEvent] = []
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in events })
    let workspace = Workspace()
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    guardApps.start()
    defer { guardApps.stop() }
    await monitor.refresh()
    XCTAssertEqual(workspace.activeID, "test.chat")
    events = [event]
    await monitor.refresh()
    await settle()
    XCTAssertNil(workspace.activeID)
    workspace.activate("md.obsidian")
    await settle()
    XCTAssertEqual(workspace.activeID, "md.obsidian")
    workspace.activate("test.chat")
    await settle()
    XCTAssertNil(workspace.activeID)
  }

  private func settle() async {
    for _ in 0..<10 { await Task.yield() }
  }

  private final class Workspace {
    var activeID: String? = "test.chat"
    var policy: NSApplication.ActivationPolicy = .regular
    var processID: pid_t = 42
    var isHidden = false
    var acceptsHide = true
    var switchesOnHide = true
    var restoreCount = 0
    var url: URL?
    func frontmost() -> ForegroundApp? {
      guard let id = activeID else { return nil }
      return ForegroundApp(
        id: id, processID: processID, isHidden: isHidden, name: id, policy: policy, bundleURL: url,
        hide: { [weak self] in
          guard let self else { return false }
          if switchesOnHide { activeID = nil }
          return acceptsHide
        },
        restore: { [weak self] in
          self?.restoreCount += 1
          self?.activeID = id
        })
    }
    func activate(_ id: String) {
      activeID = id
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }
  }

  func testManualChecksVisibleAppsWithoutTakingFocusAndRechecksExpiredGrant() async throws {
    let mode = profile
    var elapsed = 0.0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { self.start.addingTimeInterval(elapsed) },
      uptime: { elapsed }, access: { .disabled }, accessMinutes: { 1 }, read: { _ in [] })
    let chat = Workspace()
    let video = Workspace()
    video.activeID = "test.video"
    video.processID = 43
    let allowed = Workspace()
    allowed.activeID = "md.obsidian"
    let system = Workspace()
    system.activeID = "com.apple.SecurityAgent"
    let apps = [chat, video, allowed, system]
    let guardApps = ApplicationGuard(
      monitor: monitor, frontmost: { nil }, visibleApps: { apps.compactMap { $0.frontmost() } })
    guardApps.showStatus = { XCTFail("后台检查不应抢占焦点") }
    guardApps.start()
    defer { guardApps.stop() }
    XCTAssertNil(monitor.planManual(mode, start: nil, minutes: 5))
    await settle()
    XCTAssertNil(chat.activeID)
    XCTAssertNil(video.activeID)
    XCTAssertNil(guardApps.interruption)

    monitor.beginHold(.application("test.chat"), reason: "测试")
    elapsed = 30
    XCTAssertTrue(monitor.completeHold())
    chat.activeID = "test.chat"
    await settle()
    XCTAssertEqual(chat.activeID, "test.chat")
    elapsed = 90
    monitor.tick()
    await settle()
    XCTAssertNil(chat.activeID)
    XCTAssertEqual(allowed.activeID, "md.obsidian")
    XCTAssertEqual(system.activeID, "com.apple.SecurityAgent")
  }

  func testEssentialSystemActionsStayAvailableEvenWithEmptyWhitelist() async {
    var mode = profile
    mode.appIDs = []
    let time = start
    let item = event
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    await monitor.refresh()
    let workspace = Workspace()
    workspace.activeID = nil
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    guardApps.start()
    defer { guardApps.stop() }
    for id in [
      "local.ytiv.mac", "com.apple.SecurityAgent", "com.apple.tcc.AuthorizationPromptService",
      "com.apple.TextInputSwitcher", "com.apple.systempreferences", "com.apple.loginwindow",
    ] {
      workspace.activate(id)
      await settle()
      XCTAssertEqual(workspace.activeID, id)
    }
    workspace.url = URL(fileURLWithPath: "/Library/Input Methods/Example.app")
    workspace.activate("example.ime")
    await settle()
    XCTAssertEqual(workspace.activeID, "example.ime")
    workspace.url = nil
    workspace.policy = .accessory
    workspace.activate("example.agent")
    await settle()
    XCTAssertEqual(workspace.activeID, "example.agent")
    workspace.policy = .regular
    workspace.activate("com.apple.Safari")
    await settle()
    XCTAssertNil(workspace.activeID)
  }

  func testGrantOnlyAllowsOneAppAndExpiryChecksUnchangedForeground() async throws {
    let item = event
    let mode = profile
    let time = start
    var clock: TimeInterval = 0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, uptime: { clock }, read: { _ in [item] })
    let workspace = Workspace()
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    await monitor.start()
    guardApps.start()
    defer {
      guardApps.stop()
      monitor.stop()
    }
    XCTAssertEqual(guardApps.interruption?.id, "test.chat")
    monitor.beginHold(.application("test.chat"), reason: "确认面试地点")
    clock = 30
    XCTAssertTrue(monitor.completeHold())
    await settle()
    XCTAssertNil(guardApps.interruption)
    XCTAssertEqual(workspace.activeID, "test.chat")
    workspace.activate("test.video")
    await settle()
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(guardApps.interruption?.id, "test.video")
    workspace.activate("test.chat")
    await settle()
    XCTAssertEqual(workspace.activeID, "test.chat")
    clock = 209
    try await Task.sleep(for: .milliseconds(1250))
    XCTAssertEqual(workspace.activeID, "test.chat")
    clock = 210
    try await Task.sleep(for: .milliseconds(1250))
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(guardApps.interruption?.id, "test.chat")
  }

  func testModeChangeRechecksFrontmostAndDiscardsPreviousNotice() async {
    let time = start
    var item = event
    let first = profile
    var second = FocusProfile(name: "阅读")
    second.tags = ["#read"]
    second.applicationMode = .block
    second.appIDs = ["test.chat"]
    var clock: TimeInterval = 0
    let monitor = FocusMonitor(
      profiles: { [first, second] }, now: { time }, uptime: { clock }, read: { _ in [item] })
    await monitor.refresh()
    monitor.beginHold(.application("test.chat"), reason: "回复")
    clock = 30
    XCTAssertTrue(monitor.completeHold())
    let workspace = Workspace()
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    guardApps.start()
    XCTAssertEqual(workspace.activeID, "test.chat")
    item.title = "阅读 #read"
    await monitor.refresh()
    await settle()
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(guardApps.interruption?.id, "test.chat")
    item.title = "练习 #jp"
    await monitor.refresh()
    await settle()
    XCTAssertNil(guardApps.interruption)
    guardApps.stop()
    workspace.activate("test.chat")
    await settle()
    XCTAssertEqual(workspace.activeID, "test.chat")
  }

  func testChromeDisconnectGraceRecoveryAndTemporaryAccess() async {
    let chrome = "com.google.Chrome"
    var mode = profile
    mode.applicationMode = .unrestricted
    mode.websiteMode = .allow
    mode.domains = ["chatgpt.com"]
    var clock = 0.0
    var running = false
    let time = start
    let item = event
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, uptime: { clock },
      chromeRunning: { running }, read: { _ in [item] })
    let connection = ChromeSession(monitor: monitor)
    let sync = Data(#"{"v":1,"type":"sync","incognito":false}"#.utf8)
    let workspace = Workspace()
    workspace.activeID = chrome
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    guardApps.start()
    defer { guardApps.stop() }
    await monitor.refresh()
    clock = 30
    running = true
    await monitor.refresh()
    clock += 5
    _ = connection.reply(to: sync)
    await monitor.refresh()
    clock += 9
    await monitor.refresh()
    await settle()
    XCTAssertEqual(workspace.activeID, chrome)
    clock += 2
    await monitor.refresh()
    await settle()
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(guardApps.interruption?.id, chrome)
    XCTAssertTrue(monitor.isAllowed(.application("md.obsidian")))
    monitor.beginHold(.application(chrome), reason: "修复扩展")
    clock += 30
    XCTAssertTrue(monitor.completeHold())
    await settle()
    XCTAssertEqual(workspace.activeID, chrome)
    clock += 180
    await monitor.refresh()
    await settle()
    XCTAssertNil(workspace.activeID)
    _ = connection.reply(to: sync)
    await settle()
    XCTAssertNil(guardApps.interruption)
    workspace.activate(chrome)
    await settle()
    XCTAssertEqual(workspace.activeID, chrome)
  }

  func testCoverageReflectsSyncWithoutRestrictingUnfilteredChrome() async {
    var mode = profile
    mode.applicationMode = .unrestricted
    let item = event
    let time = start
    var clock = 0.0
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { time }, uptime: { clock },
      chromeRunning: { true }, read: { _ in [item] })
    let connection = ChromeSession(monitor: monitor)
    await monitor.refresh()
    XCTAssertNil(monitor.chromeIncognitoAllowed)
    _ = connection.reply(to: Data(#"{"v":1,"type":"sync","incognito":false}"#.utf8))
    XCTAssertEqual(monitor.chromeIncognitoAllowed, false)
    _ = connection.reply(to: Data(#"{"v":1,"type":"sync","incognito":true}"#.utf8))
    XCTAssertEqual(monitor.chromeIncognitoAllowed, true)
    clock = 15
    await monitor.refresh()
    XCTAssertNil(monitor.chromeIncognitoAllowed)
    XCTAssertTrue(monitor.isAllowed(.application("com.google.Chrome")))
  }

  func testWakeAndRevocationReleaseBothForegroundAndChromeRules() async throws {
    var mode = profile
    mode.appIDs.append("com.google.Chrome")
    mode.websiteMode = .block
    mode.domains = ["youtube.com"]
    let base = start
    let item = event
    var elapsed = 0.0
    var access = CalendarAccess.granted
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { base.addingTimeInterval(elapsed) },
      uptime: { elapsed }, chromeRunning: { true }, access: { access }, read: { _ in [item] })
    let chrome = ChromeSession(monitor: monitor)
    func policy() throws -> String? {
      let data = try XCTUnwrap(
        chrome.reply(to: Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)))
      let message = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
      return message["type"] as? String
    }
    let workspace = Workspace()
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: workspace.frontmost)
    await monitor.start()
    guardApps.start()
    defer {
      guardApps.stop()
      monitor.stop()
    }
    XCTAssertEqual(try policy(), "state")
    XCTAssertNil(workspace.activeID)
    monitor.beginHold(.website("youtube.com"), reason: "练习")
    elapsed = 30
    XCTAssertTrue(monitor.completeHold())
    elapsed = 300
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(monitor.remaining, 1500)
    XCTAssertTrue(monitor.grants.isEmpty)
    XCTAssertFalse(monitor.isAllowed(.website("youtube.com")))
    XCTAssertEqual(try policy(), "state")
    access = .denied
    await monitor.refresh()
    await settle()
    XCTAssertEqual(monitor.access, .denied)
    XCTAssertEqual(try policy(), "clear")
    XCTAssertNil(guardApps.interruption)
    workspace.activate("test.chat")
    await settle()
    XCTAssertEqual(workspace.activeID, "test.chat")
    access = .granted
    await monitor.refresh()
    await settle()
    XCTAssertNil(workspace.activeID)
    XCTAssertEqual(try policy(), "state")
    elapsed = 1801
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(try policy(), "clear")
    XCTAssertNil(monitor.current)
    XCTAssertNil(guardApps.interruption)
    XCTAssertFalse(monitor.chromeDisconnected)
    XCTAssertTrue(monitor.isAllowed(.application("test.chat")))
  }

  private func blockedApp(
    in workspace: Workspace, waitForSwitch: @escaping @MainActor () async throws -> Void = {}
  ) async -> ApplicationGuard {
    let item = event
    let mode = profile
    let time = start
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    await monitor.refresh()
    workspace.switchesOnHide = false
    return ApplicationGuard(
      monitor: monitor, frontmost: workspace.frontmost, waitForSwitch: waitForSwitch)
  }

  func testHideRefusalWithSuccessfulSwitchDoesNotWarn() async {
    let workspace = Workspace()
    workspace.acceptsHide = false
    let guardApps = await blockedApp(in: workspace)
    guardApps.showStatus = { workspace.activeID = nil }
    guardApps.start()
    defer { guardApps.stop() }
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
  }

  func testAcceptedHideStillWarnsIfRestrictedAppRemainsActive() async {
    let workspace = Workspace()
    let guardApps = await blockedApp(in: workspace)
    guardApps.start()
    defer { guardApps.stop() }
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, true)
  }

  func testLateHideClearsWarningWithoutAnotherActivation() async {
    let workspace = Workspace()
    let guardApps = await blockedApp(in: workspace)
    var presentations = 0
    guardApps.showStatus = { presentations += 1 }
    guardApps.start()
    defer { guardApps.stop() }
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, true)
    workspace.isHidden = true
    NSWorkspace.shared.notificationCenter.post(
      name: NSWorkspace.didHideApplicationNotification, object: nil)
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    XCTAssertEqual(presentations, 1)
  }

  func testHiddenOrReplacedProcessDoesNotWarn() async {
    for hidden in [true, false] {
      let workspace = Workspace()
      workspace.acceptsHide = false
      let guardApps = await blockedApp(in: workspace) {
        if hidden { workspace.isHidden = true } else { workspace.processID += 1 }
      }
      guardApps.start()
      defer { guardApps.stop() }
      await settle()
      XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    }
  }

  func testReactivationWithStaleHiddenFlagStillIntercepts() async {
    let workspace = Workspace()
    let guardApps = await blockedApp(in: workspace)
    guardApps.start()
    defer { guardApps.stop() }
    guardApps.dismiss()
    workspace.isHidden = true
    workspace.activate("test.chat")
    await settle()
    XCTAssertEqual(guardApps.interruption?.id, "test.chat")
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
  }

  func testReplacedOrDismissedNoticeIgnoresPendingChecks() async {
    let workspace = Workspace()
    var checks: [CheckedContinuation<Void, Never>] = []
    let guardApps = await blockedApp(in: workspace) {
      await withCheckedContinuation { checks.append($0) }
    }
    guardApps.start()
    defer {
      guardApps.stop()
      for check in checks { check.resume() }
    }
    await settle()
    workspace.activate("test.video")
    await settle()
    XCTAssertEqual(guardApps.interruption?.id, "test.video")
    XCTAssertEqual(checks.count, 2)
    guard checks.count == 2 else { return }
    checks.removeFirst().resume()
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    guardApps.dismiss()
    checks.removeFirst().resume()
    await settle()
    XCTAssertNil(guardApps.interruption)
  }

  func testHideRefusalShowsFallbackWithoutRepeatedFocusStealing() async {
    let item = event
    let mode = profile
    let time = start
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    await monitor.refresh()
    let workspace = Workspace()
    workspace.acceptsHide = false
    workspace.switchesOnHide = false
    let guardApps = ApplicationGuard(
      monitor: monitor, frontmost: workspace.frontmost, waitForSwitch: {})
    var presentations = 0
    guardApps.showStatus = { presentations += 1 }
    guardApps.start()
    defer { guardApps.stop() }
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, true)
    XCTAssertEqual(presentations, 1)
    await monitor.refresh()
    await settle()
    XCTAssertEqual(
      presentations, 1, "A calendar rescan must not present the same interruption again")
    workspace.activate("md.obsidian")
    await settle()
    XCTAssertEqual(guardApps.interruption?.needsManualSwitch, false)
    XCTAssertEqual(workspace.restoreCount, 0)
  }
}
