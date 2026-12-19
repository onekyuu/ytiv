import XCTest

@MainActor
final class ProfileWindowTests: XCTestCase {
  private func launchIsolatedApp() throws -> XCUIApplication {
    let app = XCUIApplication()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    app.launch()
    continueAfterFailure = false
    return app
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
}
