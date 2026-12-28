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

  private var target = CGRect.zero
  private var client: pid_t = 0

  private func coveringWindow(_ pad: NSRunningApplication) -> pid_t? {
    let windows =
      CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
    for entry in windows ?? [] {
      guard let owner = entry[kCGWindowOwnerPID as String] as? pid_t,
        owner == client || owner == pad.processIdentifier,
        entry[kCGWindowLayer as String] as? Int == 0,
        let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds)
      else { continue }
      // Match both bounds so a larger Ytiv settings window cannot count as a cover.
      if rect.insetBy(dx: -4, dy: -4).contains(target)
        && target.insetBy(dx: -4, dy: -4).contains(rect)
      {
        return owner
      }
    }
    return nil
  }

  private func waitForReinterception(_ pad: NSRunningApplication) async throws {
    try await waitForState("再次激活后文稿应被隐藏或遮挡", timeout: .seconds(3)) {
      !pad.isActive && (pad.isHidden || coveringWindow(pad) == client)
    }
    XCTAssertFalse(pad.isTerminated)
  }

  private func waitForHide(_ pad: NSRunningApplication, timeout: Duration) async throws {
    try await waitForState("测试文稿必须隐藏，不能只切走焦点", timeout: timeout) { pad.isHidden }
    XCTAssertFalse(pad.isTerminated)
  }

  private func launchAndBlock(
    otherDisplay: Bool = false, fullScreen: Bool = false, manual: Bool = false,
    refuseHide: Bool = false
  ) async throws -> (XCUIApplication, XCUIApplication, NSRunningApplication) {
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
      {"temporaryAccessMinutes":\(otherDisplay ? 5 : 1),"profiles":[{
        "id":"4BBF346D-934C-4AF7-ACB7-03897D15818B","name":"面试练习","tags":["#jp"],
        "calendars":[],"isEnabled":true,"applicationMode":"block","websiteMode":"unrestricted",
        "appIDs":["local.ytiv.testpad"],"domains":[]}]}
      """
    try Data(json.utf8).write(to: folder.appendingPathComponent("settings.json"))
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    if !manual { app.launchEnvironment["YTIV_UI_TEST_EVENT"] = "模拟问答 #jp" }
    if refuseHide {
      app.launchEnvironment["YTIV_UI_TEST_REFUSE_HIDE"] = "1"
      app.launchEnvironment["YTIV_UI_TEST_FAST_HOLD"] = "1"
    }
    app.launch()
    let clientURL = padURL.deletingLastPathComponent().appendingPathComponent("Ytiv.app")
    client = try XCTUnwrap(
      NSWorkspace.shared.runningApplications.first {
        $0.bundleURL?.path == clientURL.path
      }
    ).processIdentifier
    if otherDisplay {
      let screens = NSScreen.screens
      let main = app.windows["main"].frame
      let index = try XCTUnwrap(
        screens.firstIndex { screen in
          !screen.frame.contains(CGPoint(x: main.midX, y: screens[0].frame.maxY - main.midY))
        })
      pad.launchEnvironment["YTIV_PAD_SCREEN"] = String(index)
      if fullScreen { pad.launchEnvironment["YTIV_PAD_FULLSCREEN"] = "1" }
    }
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
    target = pad.windows.firstMatch.frame
    XCTAssertEqual(coveringWindow(running), running.processIdentifier)
    if manual {
      app.activate()
      app.buttons["manualFocus"].click()
      app.buttons["confirmManual"].click()
      XCTAssertTrue(app.staticTexts["currentMode"].waitForExistence(timeout: 3))
    }
    if !refuseHide {
      try await waitForHide(running, timeout: .seconds(10))
    }
    return (app, pad, running)
  }

  func testManualHidesAlreadyOpenWindow() async throws {
    let (app, pad, running) = try await launchAndBlock(manual: true)
    XCTAssertFalse(app.staticTexts["interceptedApplication"].exists)
    pad.activate()
    XCTAssertTrue(app.staticTexts["interceptedApplication"].waitForExistence(timeout: 3))
    try await waitForReinterception(running)
  }

  func testManualPreservesDraftAndEndsAfterConfirmation() async throws {
    let (app, pad, running) = try await launchAndBlock(manual: true)
    app.activate()
    app.buttons["endSession"].click()
    let reason = app.textFields["endReason"]
    reason.click()
    reason.typeText("123")
    XCTAssertTrue(app.buttons["requestEnd"].isEnabled)
    app.buttons["requestEnd"].click()
    let confirm = app.buttons["confirmEnd"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 3))
    XCTAssertFalse(confirm.isEnabled)
    try await waitForState("End confirmation", timeout: .seconds(67)) { confirm.isEnabled }
    confirm.click()
    XCTAssertTrue(app.buttons["endSession"].waitForNonExistence(timeout: 3))
    pad.activate()
    try await waitForState("Test pad returns", timeout: .seconds(4)) { running.isActive }
    XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
  }

  func testManualCoversOrdinaryWindowWhenHideIsRefused() async throws {
    try await verifyCover(otherDisplay: false, fullScreen: false)
  }

  func testMaximizedWindowOnOtherDisplayIsCovered() async throws {
    try await verifyCover(otherDisplay: true, fullScreen: false)
  }

  func testFullScreenWindowOnOtherDisplayIsCovered() async throws {
    try await verifyCover(otherDisplay: true, fullScreen: true)
  }

  private func verifyCover(otherDisplay: Bool, fullScreen: Bool) async throws {
    try XCTSkipIf(otherDisplay && NSScreen.screens.count < 2, "Requires two displays")
    let (app, pad, running) = try await launchAndBlock(
      otherDisplay: otherDisplay, fullScreen: fullScreen, manual: !otherDisplay, refuseHide: true)
    if otherDisplay {
      XCTAssertTrue(app.staticTexts["interceptedApplication"].waitForExistence(timeout: 10))
    }
    XCTAssertFalse(running.isHidden)
    if otherDisplay {
      let main = app.windows["main"].frame
      XCTAssertFalse(target.contains(CGPoint(x: main.midX, y: main.midY)))
    }
    try await waitForState("Visible test document must be covered", timeout: .seconds(4)) {
      coveringWindow(running) == client
    }
    XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
    if !otherDisplay { pad.activate() }
    XCTAssertTrue(app.buttons["dismissInterception"].waitForExistence(timeout: 3))
    app.buttons["dismissInterception"].click()
    XCTAssertEqual(coveringWindow(running), client)
    pad.activate()
    XCTAssertTrue(app.buttons["unlockInterceptedApp"].waitForExistence(timeout: 4))
    try await waitForState("Reactivation must not reveal the document", timeout: .seconds(3)) {
      coveringWindow(running) == client
    }
    if fullScreen {
      grantAccess(app, duration: 2)
      try await waitForState("Grant must uncover the original document", timeout: .seconds(4)) {
        coveringWindow(running) == running.processIdentifier
      }
      try await waitForState("Grant must return focus to the test pad", timeout: .seconds(4)) {
        running.isActive
      }
      XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
    }
    pad.terminate()
    try await waitForState("Cover must leave with its target", timeout: .seconds(3)) {
      coveringWindow(running) == nil
    }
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
    try await waitForReinterception(running)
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

  private func grantAccess(_ app: XCUIApplication, duration: TimeInterval = 31) {
    let unlock = app.buttons["unlockInterceptedApp"]
    XCTAssertTrue(unlock.waitForExistence(timeout: 3))
    unlock.click()
    let reason = app.textFields["exceptionReason"]
    reason.click()
    reason.typeText("123")
    let hold = app.buttons["holdAccess"]
    XCTAssertTrue(hold.isEnabled)
    let center = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.click(forDuration: duration, thenDragTo: center)
  }

  func testDirectGrantReturnsToDraftAndExpiresWithoutSwitch() async throws {
    let (app, pad, running) = try await launchAndBlock()
    grantAccess(app)
    try await waitForState("Grant must return to the same test pad", timeout: .seconds(5)) {
      running.isActive && !running.isHidden
    }
    XCTAssertEqual(pad.textFields["scratchText"].value as? String, "9527")
    let beganWaiting = ContinuousClock.now
    try await waitForState("Expiry must hide the test pad", timeout: .seconds(65)) {
      running.isHidden
    }
    XCTAssertGreaterThan(beganWaiting.duration(to: .now), .seconds(50))
    XCTAssertTrue(app.buttons["unlockInterceptedApp"].waitForExistence(timeout: 3))
    XCTAssertFalse(running.isTerminated)
  }
}
