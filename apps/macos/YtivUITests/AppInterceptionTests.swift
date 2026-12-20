import AppKit
import XCTest

@MainActor
final class AppInterceptionTests: XCTestCase {
  // NSRunningApplication updates its state on the next main run loop turn.
  private func waitForState(
    _ description: String, timeout: Duration, file: StaticString = #filePath, line: UInt = #line,
    _ condition: () -> Bool
  ) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
      guard ContinuousClock.now < deadline else {
        XCTFail(description, file: file, line: line)
        return
      }
      try await Task.sleep(for: .milliseconds(100))
    }
  }

  private func waitForInterception(_ pad: NSRunningApplication, timeout: Duration) async throws {
    let client = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "Ytiv.app")
    try await waitForState("Test pad must hide or yield focus to Ytiv", timeout: timeout) {
      let foreground = NSWorkspace.shared.frontmostApplication
      return pad.isHidden || (!pad.isActive && foreground?.bundleURL?.path == client.path)
    }
    XCTAssertFalse(pad.isTerminated)
    XCTContext.runActivity(named: pad.isHidden ? "Test pad hidden" : "Ytiv took focus") { _ in }
  }

  private func launchAndBlock() async throws -> (
    XCUIApplication, XCUIApplication, NSRunningApplication
  ) {
    continueAfterFailure = false
    let app = XCUIApplication()
    let padURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "YtivTestPad.app")
    let pad = XCUIApplication(url: padURL)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { @MainActor in
      app.terminate()
      pad.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    let json = """
      {"temporaryAccessMinutes":1,"profiles":[{
        "id":"4BBF346D-934C-4AF7-ACB7-03897D15818B","name":"面试练习","tags":["#jp"],
        "calendars":[],"isEnabled":true,"applicationMode":"block","websiteMode":"unrestricted",
        "appIDs":["local.ytiv.testpad"],"domains":[]}]}
      """
    try Data(json.utf8).write(to: folder.appendingPathComponent("settings.json"))
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    app.launchEnvironment["YTIV_UI_TEST_EVENT"] = "模拟问答 #jp"
    app.launch()
    pad.launch()
    let document = pad.textFields["scratchText"]
    document.click()
    document.typeText("9527")
    XCTAssertEqual(document.value as? String, "9527")
    let running = try XCTUnwrap(
      NSRunningApplication.runningApplications(
        withBundleIdentifier: "local.ytiv.testpad"
      ).first { $0.bundleURL == padURL || $0.bundleURL?.path == padURL.path })
    pad.activate()
    try await waitForState("Test pad must be frontmost before focus starts", timeout: .seconds(3)) {
      NSWorkspace.shared.frontmostApplication == running
    }
    try await waitForInterception(running, timeout: .seconds(10))
    return (app, pad, running)
  }

  func testCalendarPairInMenuAndForeground() async throws {
    guard let path = ProcessInfo.processInfo.environment["YTIV_PAIR_DIRECTORY"] else {
      throw XCTSkip("Run npm run test:calendar with a dedicated calendar.")
    }
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = path
    app.launchEnvironment["YTIV_UI_TEST_PAIR"] = "1"
    let padURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(
      "YtivTestPad.app")
    let pad = XCUIApplication(url: padURL)
    addTeardownBlock { @MainActor in
      app.terminate()
      pad.terminate()
    }
    app.launch()
    pad.launch()
    let running = try XCTUnwrap(
      NSRunningApplication.runningApplications(
        withBundleIdentifier: "local.ytiv.testpad"
      ).first { $0.bundleURL?.path == padURL.path })
    let item = app.statusItems["ytivStatus"]
    let mode = app.staticTexts["currentMode"]
    XCTAssertTrue(item.waitForExistence(timeout: 4))
    XCTAssertFalse(mode.exists)
    for _ in 1...2 {
      pad.activate()
      try await waitForState("Test pad should be available outside focus", timeout: .seconds(4)) {
        running.isActive && !running.isHidden
      }
      XCTAssertTrue(mode.waitForExistence(timeout: 20))
      XCTAssertEqual(mode.value as? String, "日语面试")
      XCTAssertTrue(item.label.contains(":"))
      try await waitForState("The active test pad should be hidden", timeout: .seconds(3)) {
        running.isHidden
      }
      XCTAssertTrue(app.staticTexts["interceptedApplication"].exists)
      XCTAssertTrue(mode.waitForNonExistence(timeout: 18))
      XCTAssertEqual(item.label, "Ytiv")
      XCTAssertFalse(app.staticTexts["interceptedApplication"].exists)
    }
    pad.activate()
    try await waitForState("Test pad should be usable after focus", timeout: .seconds(4)) {
      running.isActive && !running.isHidden
    }
    try await Task.sleep(for: .seconds(3))
    XCTAssertFalse(running.isHidden)
  }

  func testFocusStartsOverAnUnsavedDocument() async throws {
    let (app, pad, running) = try await launchAndBlock()
    let prompt = app.staticTexts["interceptedApplication"]
    XCTAssertTrue(prompt.waitForExistence(timeout: 3))
    XCTAssertTrue((prompt.value as? String)?.contains("YtivTestPad") == true)
    XCTAssertTrue(app.staticTexts["interceptionReason"].exists)
    XCTAssertTrue(app.staticTexts["interceptionEnd"].exists)
    XCTAssertFalse(app.staticTexts["interceptionWarning"].waitForExistence(timeout: 1))
    app.buttons["dismissInterception"].click()
    XCTAssertTrue(prompt.waitForNonExistence(timeout: 2))
    running.unhide()
    running.activate()
    XCTAssertTrue(prompt.waitForExistence(timeout: 5))
    try await waitForInterception(running, timeout: .seconds(3))
    XCTAssertFalse(app.staticTexts["interceptionWarning"].waitForExistence(timeout: 1))
    app.buttons["unlockInterceptedApp"].click()
    XCTAssertTrue(app.textFields["exceptionReason"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.textFields["accessHost"].exists)
    XCTAssertTrue(app.staticTexts["blockedTarget"].exists)
    app.buttons["cancelException"].click()
    app.terminate()
    pad.activate()
    XCTAssertFalse(running.isTerminated)
    XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
  }

  func testDirectGrantReturnsToDraftAndExpiresWithoutSwitch() async throws {
    let (app, pad, running) = try await launchAndBlock()
    let unlock = app.buttons["unlockInterceptedApp"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    unlock.click()
    let reason = app.textFields["exceptionReason"]
    reason.click()
    reason.typeText("123")
    let hold = app.buttons["holdAccess"]
    XCTAssertTrue(hold.isEnabled)
    let center = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.click(forDuration: 31, thenDragTo: center)
    try await waitForState("Grant must return to the same test pad", timeout: .seconds(5)) {
      running.isActive && !running.isHidden
    }
    XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
    let beganWaiting = ContinuousClock.now
    try await waitForState("Expiry must hide the test pad", timeout: .seconds(65)) {
      running.isHidden
    }
    XCTAssertGreaterThan(beganWaiting.duration(to: .now), .seconds(50))
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    XCTAssertFalse(running.isTerminated)
  }
}
