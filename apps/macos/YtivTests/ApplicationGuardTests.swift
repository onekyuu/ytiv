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
    var url: URL?
    func frontmost() -> ForegroundApp? {
      guard let id = activeID else { return nil }
      return ForegroundApp(
        id: id, name: id, policy: policy, bundleURL: url,
        hide: { [weak self] in
          self?.activeID = nil
          return true
        }, restore: { [weak self] in self?.activeID = id })
    }
    func activate(_ id: String) {
      activeID = id
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }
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

  func testHideRefusalShowsFallbackWithoutRepeatedFocusStealing() async {
    let item = event
    let mode = profile
    let time = start
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    await monitor.refresh()
    let app = ForegroundApp(
      id: "test.busy", name: "Busy", policy: .regular, bundleURL: nil,
      hide: { false }, restore: { XCTFail("No grant was issued") })
    let guardApps = ApplicationGuard(monitor: monitor, frontmost: { app })
    var presentations = 0
    guardApps.showStatus = { presentations += 1 }
    guardApps.start()
    defer { guardApps.stop() }
    XCTAssertEqual(guardApps.interruption?.hideRequested, false)
    XCTAssertEqual(presentations, 1)
    await monitor.refresh()
    await settle()
    XCTAssertEqual(
      presentations, 1, "A calendar rescan must not present the same interruption again")
  }
}
