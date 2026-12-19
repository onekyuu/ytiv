import XCTest

@MainActor
final class ProfileWindowTests: XCTestCase {
  private func launchIsolatedApp(withSchedule: Bool = false) throws -> XCUIApplication {
    let app = XCUIApplication()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    if withSchedule {
      let json = """
        {"temporaryAccessMinutes":3,"profiles":[{
          "id":"E713344D-D2F9-475A-8522-8001A25704C7","name":"面试练习",
          "tags":["#jp"],"calendars":[],"isEnabled":true,
          "applicationMode":"allow","websiteMode":"allow",
          "appIDs":["com.google.Chrome"],"domains":["chatgpt.com"]}]}
        """
      try Data(json.utf8).write(to: folder.appendingPathComponent("settings.json"))
      app.launchEnvironment["YTIV_UI_TEST_EVENT"] = "模拟问答 #jp"
    }
    app.launch()
    continueAfterFailure = false
    return app
  }

  func testBackgroundScheduleAndReopen() throws {
    let app = try launchIsolatedApp(withSchedule: true)
    let window = app.windows["main"]
    XCTAssertTrue(window.waitForExistence(timeout: 4))
    let item = app.statusItems["ytivStatus"]
    XCTAssertTrue(item.waitForExistence(timeout: 2))
    window.buttons[XCUIIdentifierCloseWindow].click()
    XCTAssertTrue(window.waitForNonExistence(timeout: 2))
    let running = NSPredicate(
      format: "label CONTAINS ':' OR title CONTAINS ':' OR value CONTAINS ':'")
    let ticking = XCTNSPredicateExpectation(predicate: running, object: item)
    XCTAssertEqual(XCTWaiter.wait(for: [ticking], timeout: 12), .completed)
    item.click()
    XCTAssertTrue(window.waitForExistence(timeout: 3))
    XCTAssertEqual(app.staticTexts["currentEvent"].value as? String, "模拟问答 #jp")
    XCTAssertEqual(app.staticTexts["currentMode"].value as? String, "面试练习")
    XCTAssertTrue(app.staticTexts["chatgpt.com"].firstMatch.exists)
  }

  func testCreateAndDeleteCopy() throws {
    let app = try launchIsolatedApp()
    let create = app.buttons["createProfile"]
    XCTAssertTrue(create.waitForExistence(timeout: 4))
    create.click()
    let name = app.textFields["profileName"]
    name.click()
    name.typeText("12345")
    XCTAssertEqual(name.value as? String, "12345")
    XCTAssertTrue(app.buttons["saveProfile"].isEnabled)
    app.buttons["saveProfile"].click()
    XCTAssertTrue(name.waitForNonExistence(timeout: 3))
    let original = app.staticTexts.matching(NSPredicate(format: "value == %@", "12345")).firstMatch
    let copy = app.staticTexts.matching(NSPredicate(format: "value == %@", "12345 副本")).firstMatch
    XCTAssertTrue(original.waitForExistence(timeout: 3))
    app.buttons["duplicateProfile"].click()
    XCTAssertTrue(copy.waitForExistence(timeout: 3))
    let enabled = app.checkBoxes["enableProfile"]
    XCTAssertEqual(enabled.value as? Int, 0)
    enabled.click()
    XCTAssertEqual(enabled.value as? Int, 1)
    app.buttons["deleteProfile"].click()
    app.sheets.buttons["确认删除"].click()
    XCTAssertTrue(copy.waitForNonExistence(timeout: 3))
    XCTAssertTrue(original.exists)
    app.buttons["editProfile"].click()
    XCTAssertEqual(name.value as? String, "12345")
  }

  func testEditorShowsRulesAndWarning() throws {
    let app = try launchIsolatedApp()
    app.buttons["createProfile"].click()
    XCTAssertTrue(app.textFields["calendarNames"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.textFields["tags"].exists)
    XCTAssertTrue(app.buttons["pickApps"].exists)
    XCTAssertTrue(app.textFields["domains"].exists)
    XCTAssertTrue(app.staticTexts["redirectNotice"].exists)
  }

  func testSettingsExposeSchedulingPermissionChromeAndLoginControls() throws {
    let app = try launchIsolatedApp()
    let settings = app.buttons["scheduleSettings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 3))
    settings.click()
    XCTAssertTrue(app.switches["calendarScheduling"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.staticTexts["calendarPermission"].exists)
    XCTAssertTrue(app.staticTexts["chromeConnection"].exists)
    XCTAssertTrue(app.switches["launchAtLogin"].exists)
    app.buttons["doneSettings"].click()
    XCTAssertTrue(app.buttons["createProfile"].isEnabled)
  }
}
