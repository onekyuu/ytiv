import FocusCore
import XCTest

@testable import Ytiv

final class HostTests: XCTestCase {
  private let origin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"

  @MainActor
  func testChromeReceivesAppReply() async throws {
    let start = Date()
    let data = try await Task.detached { [self] in
      try exchange(from: origin, message: #"{"type":"ping"}"#)
    }.value
    let size = try XCTUnwrap(
      data.prefix(4).withUnsafeBytes {
        $0.count == 4 ? $0.loadUnaligned(as: UInt32.self) : nil
      }, "Missing native reply header")
    XCTAssertEqual(Int(size), data.count - 4)
    let reply = try JSONDecoder().decode([String: String].self, from: data.dropFirst(4))
    XCTAssertEqual(reply, ["type": "pong", "client": "Ytiv"])
    let last = try XCTUnwrap(HandshakeServer.lastHandshake)
    XCTAssertGreaterThanOrEqual(last, start)
  }

  @MainActor
  func testBrowserConnectionsAreIndependent() throws {
    var tick = 0.0
    var mode = FocusProfile(name: "学习")
    mode.websiteMode = .allow
    let monitor = FocusMonitor(
      profiles: { [mode] }, now: { Date(timeIntervalSince1970: 1000 + tick) },
      uptime: { tick }, chromeRunning: { true }, read: { _ in [] })
    let channel = ChromeSession(monitor: monitor)
    let url = try XCTUnwrap(
      Bundle(for: Self.self).url(forResource: "chrome-protocol", withExtension: "json"))
    let samples = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let chrome = try JSONSerialization.data(withJSONObject: XCTUnwrap(samples["sync"]))
    let edge = try JSONSerialization.data(withJSONObject: XCTUnwrap(samples["edgeSync"]))
    XCTAssertNil(channel.reply(to: edge))
    XCTAssertNil(
      channel.reply(to: Data(#"{"type":"sync","browser":"other","v":1,"incognito":false}"#.utf8)))
    monitor.edge.enabled = true
    monitor.edgeRunning = { true }
    XCTAssertNil(monitor.planManual(mode, start: nil, minutes: 25))
    XCTAssertNotNil(channel.reply(to: edge))
    XCTAssertEqual(monitor.chromeConnection, .waiting)
    tick = 5
    monitor.tick()
    XCTAssertTrue(monitor.isAllowed(.application(FocusMonitor.chromeID)))
    tick = 11
    XCTAssertNotNil(channel.reply(to: chrome))
    monitor.tick()
    XCTAssertFalse(monitor.isAllowed(.application("com.microsoft.edgemac")))
    XCTAssertTrue(monitor.isAllowed(.application(FocusMonitor.chromeID)))
    tick = 22
    XCTAssertNotNil(channel.reply(to: edge))
    monitor.tick()
    XCTAssertTrue(monitor.isAllowed(.application("com.microsoft.edgemac")))
    XCTAssertFalse(monitor.isAllowed(.application(FocusMonitor.chromeID)))
  }

  @MainActor
  func testOnlyValidSyncMarksChromeConnectedAndRecoveryUpdatesTime() async {
    let start = Date(timeIntervalSince1970: 1000)
    var elapsed = 0.0
    let monitor = FocusMonitor(
      profiles: { [] }, now: { start.addingTimeInterval(elapsed) }, uptime: { elapsed },
      read: { _ in [] })
    let session = ChromeSession(monitor: monitor)
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    let ping = Data(#"{"type":"ping"}"#.utf8)
    XCTAssertNotNil(session.reply(to: ping))
    XCTAssertNil(session.reply(to: Data(#"{"type":"sync","v":1}"#.utf8)))
    XCTAssertEqual(monitor.chromeConnection, .waiting)
    XCTAssertNil(monitor.lastChromeSyncDate)
    _ = session.reply(to: sync)
    XCTAssertEqual(monitor.chromeConnection, .connected(incognito: false))
    XCTAssertEqual(monitor.lastChromeSyncDate, start)
    elapsed = 10
    _ = session.reply(to: ping)
    await monitor.refresh()
    XCTAssertEqual(monitor.chromeConnection, .connected(incognito: false))
    elapsed = 11
    await monitor.refresh()
    XCTAssertEqual(monitor.chromeConnection, .lost)
    XCTAssertEqual(monitor.lastChromeSyncDate, start)
    XCTAssertFalse(monitor.chromeDisconnected)
    _ = session.reply(to: sync)
    XCTAssertEqual(monitor.chromeConnection, .connected(incognito: false))
    XCTAssertEqual(monitor.lastChromeSyncDate, start.addingTimeInterval(11))
  }

  func testSyncReturnsCompleteIdleStateOnEveryConnection() async throws {
    for _ in 0..<2 {
      let data = try exchange(from: origin, message: #"{"type":"sync","v":1,"incognito":false}"#)
      XCTAssertGreaterThan(data.count, 4, "Missing native state")
      guard data.count > 4 else { return }
      let response = try XCTUnwrap(
        try JSONSerialization.jsonObject(with: data.dropFirst(4)) as? [String: Any])
      XCTAssertEqual(response["type"] as? String, "clear")
      XCTAssertEqual(response["v"] as? Int, 1)
      XCTAssertNotNil(response["instance"] as? String)
      XCTAssertNotNil(response["revision"] as? Int)
    }
  }

  @MainActor
  func testSiteRequestIsPinnedToOneRevisionAndGrantHasConfiguredDuration() async throws {
    let time = Date(timeIntervalSince1970: 1000)
    var item = FocusEvent(
      id: "one", title: "#jp", notes: "", calendarName: "test",
      start: time, end: Date(timeIntervalSince1970: 2000), isAllDay: false, isCancelled: false)
    var mode = FocusProfile(name: "面试")
    mode.tags = ["#jp"]
    mode.websiteMode = .block
    mode.domains = ["youtube.com"]
    let sync = Data(#"{"type":"sync","v":1,"incognito":false}"#.utf8)
    let request = Data(
      #"{"v":1,"type":"unlock","instance":"client-A","revision":1,"host":"www.youtube.com"}"#.utf8)
    for duration in [3, 5] {
      item.title = "#jp"
      var clock = 0.0
      var modes = [mode]
      let monitor = FocusMonitor(
        profiles: { modes }, now: { time.addingTimeInterval(clock) },
        uptime: { clock }, accessMinutes: { duration }, read: { _ in [item] })
      let session = ChromeSession(monitor: monitor, instance: "client-A")
      var targets: [String] = []
      session.showUnlock = { targets.append($0) }
      await monitor.refresh()
      _ = session.reply(to: sync)
      _ = session.reply(to: request)
      XCTAssertEqual(targets, ["www.youtube.com"])
      XCTAssertFalse(monitor.isAllowed(.website("www.youtube.com")))
      monitor.beginHold(.website("www.youtube.com"), reason: "课程")
      clock = 30
      XCTAssertTrue(monitor.completeHold())
      let response = try XCTUnwrap(session.reply(to: sync))
      let state = try XCTUnwrap(try JSONSerialization.jsonObject(with: response) as? [String: Any])
      XCTAssertEqual(
        state["grants"] as? [String: Int], ["www.youtube.com": (1030 + duration * 60) * 1000])
      modes = [mode.duplicate()]
      item.title = "#reading"
      modes[0].tags = ["#reading"]
      modes[0].isEnabled = true
      await monitor.refresh()
      _ = session.reply(to: request)
      XCTAssertEqual(targets.count, 1)
      XCTAssertFalse(monitor.isAllowed(.website("www.youtube.com")))
    }
  }

  @MainActor
  func testOnlyAllowSnapshotSendsPageHashes() async throws {
    let file = try XCTUnwrap(
      Bundle(for: Self.self).url(forResource: "chrome-protocol", withExtension: "json"))
    let samples = try XCTUnwrap(
      JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    let sync = try JSONSerialization.data(withJSONObject: XCTUnwrap(samples["sync"]))
    let now = Date(timeIntervalSince1970: 1000)
    let item = FocusEvent(
      id: "private", title: "#read", notes: "", calendarName: "test",
      start: now, end: Date(timeIntervalSince1970: 2000), isAllDay: false, isCancelled: false)
    for policy in [ListMode.allow, .block] {
      var mode = FocusProfile(name: "阅读")
      mode.websiteMode = policy
      mode.tags = ["#read"]
      mode.domains = ["work.test"]
      mode.allowedPages = [
        "https://www.bilibili.com/video/BV1AbC2De3Fg",
        "https://www.youtube.com/watch?v=aBcdEFg_1-2",
        "https://example.org/Docs?id=12",
      ]
      let monitor = FocusMonitor(profiles: { [mode] }, now: { now }, read: { _ in [item] })
      let session = ChromeSession(monitor: monitor, instance: "client-A")
      await monitor.refresh()
      let data = try XCTUnwrap(session.reply(to: sync))
      let state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
      if policy == .allow {
        XCTAssertEqual(state, samples["pageState"] as? NSDictionary)
      } else {
        XCTAssertNil(state["pageHashes"])
      }
    }
  }

  @MainActor
  func testSharedProtocolReplacesRulesAndClearsAtEnd() async throws {
    let file = try XCTUnwrap(
      Bundle(for: Self.self).url(forResource: "chrome-protocol", withExtension: "json"))
    let samples = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    let sync = try JSONSerialization.data(withJSONObject: XCTUnwrap(samples["sync"]))
    var time = Date(timeIntervalSince1970: 1000)
    let item = FocusEvent(
      id: "private", title: "私密 #jp", notes: "不发送", calendarName: "test",
      start: time, end: Date(timeIntervalSince1970: 2000), isAllDay: false, isCancelled: false)
    var mode = FocusProfile(name: "面试")
    mode.tags = ["#jp"]
    mode.websiteMode = .block
    mode.domains = ["youtube.com"]
    let monitor = FocusMonitor(profiles: { [mode] }, now: { time }, read: { _ in [item] })
    let session = ChromeSession(monitor: monitor, instance: "client-A")
    await monitor.refresh()
    for key in ["state", "state", "clear"] {
      if key == "clear" {
        time = item.end
        await monitor.refresh()
      }
      let reply = try XCTUnwrap(session.reply(to: sync))
      XCTAssertEqual(
        try JSONSerialization.jsonObject(with: reply) as? NSDictionary,
        samples[key] as? NSDictionary)
    }
    for invalid in try XCTUnwrap(samples["invalidRequests"] as? [Any]) {
      XCTAssertNil(
        session.reply(
          to: try JSONSerialization.data(withJSONObject: invalid, options: .fragmentsAllowed)))
    }
  }

  private func exchange(from sender: String, message: String) throws -> Data {
    let host = Process()
    host.executableURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "YtivHost")
    host.arguments = [sender]
    let input = Pipe()
    let output = Pipe()
    host.standardInput = input
    host.standardOutput = output
    var length = UInt32(message.utf8.count)
    let frame = withUnsafeBytes(of: &length) { Data($0) } + Data(message.utf8)
    try input.fileHandleForWriting.write(contentsOf: frame)
    try input.fileHandleForWriting.close()
    try host.run()
    host.waitUntilExit()
    return output.fileHandleForReading.readDataToEndOfFile()
  }

  func testRejectsDifferentOrigin() throws {
    let data = try exchange(from: origin + "other", message: #"{"type":"ping"}"#)
    XCTAssertTrue(data.isEmpty)
  }

  func testRejectsUnknownMessage() async throws {
    XCTAssertTrue(try exchange(from: origin, message: #"{"type":"unknown"}"#).isEmpty)
  }
}
