import XCTest

@MainActor
final class ProfileWindowTests: XCTestCase {
  func testReserveAndCancelManual() throws {
    let app = try launchIsolatedApp(manualMode: true)
    let launch = app.buttons["manualFocus"]
    XCTAssertTrue(launch.waitForExistence(timeout: 4))
    launch.click()
    let scheduled = app.radioButtons["指定时间"]
    XCTAssertTrue(scheduled.waitForExistence(timeout: 4))
    scheduled.click()
    app.buttons["confirmManual"].click()
    let cancel = app.buttons["cancelReservation"]
    XCTAssertTrue(cancel.waitForExistence(timeout: 4))
    cancel.click()
    XCTAssertTrue(launch.waitForExistence(timeout: 4))
    XCTAssertTrue(launch.isEnabled)
  }

  func testManualWithoutCalendar() throws {
    let dual = ProcessInfo.processInfo.environment["YTIV_TEST_DUAL"] == "1"
    let app = try launchIsolatedApp(manualMode: true, installation: dual)
    if dual {
      let edge = app.buttons["selectEdge"]
      XCTAssertTrue(edge.waitForExistence(timeout: 4))
      edge.click()
      app.buttons["installIntegration"].click()
      app.buttons["skipSetup"].click()
    }
    let launch = app.buttons["manualFocus"]
    XCTAssertTrue(launch.waitForExistence(timeout: 4))
    launch.click()
    XCTAssertTrue(app.textFields["manualMinutes"].waitForExistence(timeout: 3))
    app.buttons["confirmManual"].click()
    XCTAssertTrue(app.staticTexts["currentMode"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["endSession"].isEnabled)
    XCTAssertFalse(app.buttons["manualFocus"].isEnabled)
    if dual {
      app.buttons["scheduleSettings"].click()
      XCTAssertTrue(app.staticTexts["edgeLastSync"].waitForExistence(timeout: 35))
      XCTAssertTrue(app.staticTexts["chromeLastSync"].waitForExistence(timeout: 10))
      XCTAssertEqual(app.staticTexts["edgeConnection"].value as? String, "已连接")
      XCTAssertEqual(app.staticTexts["chromeConnection"].value as? String, "已连接")
      let lost = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "value == %@", "已断开"),
        object: app.staticTexts["edgeConnection"])
      XCTAssertEqual(XCTWaiter.wait(for: [lost], timeout: 24), .completed)
      XCTAssertEqual(app.staticTexts["chromeConnection"].value as? String, "已连接")
    }
  }

  func testCalDAVSetupWithoutGoogleKeepsOriginalSourceOnCancel() throws {
    let app = try launchIsolatedApp()
    app.buttons["scheduleSettings"].click()
    app.buttons["chooseCalendarSource"].click()
    app.buttons["source-caldav"].click()
    XCTAssertTrue(app.textFields["davServer"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.staticTexts["开启自动专注后，CalDAV 日程通常每 1 分钟刷新一次。"].exists)
    XCTAssertTrue(app.textFields["davUsername"].exists)
    XCTAssertTrue(app.secureTextFields["davPassword"].exists)
    XCTAssertFalse(app.buttons["connectDAV"].isEnabled)
    app.buttons["cancelCalendarSetup"].click()
    XCTAssertTrue(app.switches["calendarScheduling"].waitForExistence(timeout: 2))
    app.buttons["chooseCalendarSource"].click()
    XCTAssertTrue(app.buttons["使用 Apple 日历"].waitForExistence(timeout: 2))
  }

  func testCloudSetupDoesNotChangeSourceOnCancel() throws {
    let app = try launchIsolatedApp()
    app.buttons["scheduleSettings"].click()
    let choose = app.buttons["chooseCalendarSource"]
    XCTAssertTrue(choose.waitForExistence(timeout: 3))
    choose.click()
    XCTAssertTrue(app.buttons["source-google"].waitForExistence(timeout: 3))
    XCTAssertFalse(app.buttons["source-notion"].exists)
    XCTAssertFalse(app.buttons["source-outlook"].exists)
    XCTAssertFalse(app.buttons["source-google"].isEnabled)
    XCTAssertTrue(app.buttons["source-apple"].isEnabled)
    app.buttons["source-apple"].click()
    app.buttons["cancelCalendarSetup"].click()
    XCTAssertTrue(choose.waitForExistence(timeout: 3))
    XCTAssertTrue(app.switches["calendarScheduling"].exists)
  }

  func testBundledGoogleClientEnablesConsentWithoutChangingSource() throws {
    let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Ytiv.app")
    let bundle = try XCTUnwrap(Bundle(url: url))
    let id = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "YtivGoogleClientID") as? String)
    let secret = try XCTUnwrap(
      bundle.object(forInfoDictionaryKey: "YtivGoogleClientSecret") as? String)
    let configured = !id.isEmpty && !secret.isEmpty
    let app = try launchIsolatedApp(useBundledClient: true)
    app.buttons["scheduleSettings"].click()
    app.buttons["chooseCalendarSource"].click()
    let google = app.buttons["source-google"]
    XCTAssertTrue(google.waitForExistence(timeout: 3))
    XCTAssertEqual(google.isEnabled, configured)
    if configured {
      google.click()
      XCTAssertTrue(app.buttons["在浏览器中授权 Google Calendar"].waitForExistence(timeout: 3))
    }
    app.buttons["cancelCalendarSetup"].click()
    XCTAssertTrue(app.switches["calendarScheduling"].waitForExistence(timeout: 3))
    XCTAssertEqual(app.switches["calendarScheduling"].value as? Int, 0)
  }

  private func launchIsolatedApp(
    withSchedule: Bool = false, blockSite: Bool = false,
    calendars: [String]? = nil, useBundledClient: Bool = false, manualMode: Bool = false,
    installation: Bool = false
  ) throws
    -> XCUIApplication
  {
    let app = XCUIApplication()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    if installation { app.launchEnvironment["YTIV_UI_TEST_INSTALLATION"] = "1" }
    if !useBundledClient { app.launchEnvironment["YTIV_UI_TEST_NO_CALENDAR_CLIENTS"] = "1" }
    if let calendars {
      app.launchEnvironment["YTIV_UI_TEST_CALENDARS"] = String(
        decoding: try JSONEncoder().encode(calendars), as: UTF8.self)
    }
    if withSchedule || manualMode {
      let json = """
        {"temporaryAccessMinutes":3,"profiles":[{
          "id":"E713344D-D2F9-475A-8522-8001A25704C7","name":"面试练习",
          "tags":["#jp"],"calendars":[],"isEnabled":true,
          "applicationMode":"\(manualMode ? "unrestricted" : "allow")","websiteMode":"\(blockSite ? "block" : "allow")",
          "appIDs":["com.google.Chrome"],"domains":["chatgpt.com"]}]}
        """
      try Data(json.utf8).write(to: folder.appendingPathComponent("settings.json"))
      if withSchedule { app.launchEnvironment["YTIV_UI_TEST_EVENT"] = "模拟问答 #jp" }
    }
    app.launch()
    continueAfterFailure = false
    return app
  }

  func testGrantedCalendarMatchesIdleStatusAfterDone() throws {
    continueAfterFailure = false
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let app = XCUIApplication()
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    app.launchEnvironment["YTIV_UI_TEST_PERMISSION"] = "1"
    app.launchArguments = ["-calendarScheduling", "YES"]
    app.launch()
    let unavailable = app.staticTexts["日历访问不可用，请重新授权。自动专注已暂停。"]
    XCTAssertTrue(unavailable.waitForExistence(timeout: 4))
    app.buttons["scheduleSettings"].click()
    let permission = app.staticTexts["calendarPermission"]
    XCTAssertTrue(permission.waitForExistence(timeout: 3))
    app.buttons["请求日历权限"].click()
    let granted = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "日历权限已授予"), object: permission)
    XCTAssertEqual(XCTWaiter.wait(for: [granted], timeout: 3), .completed)
    app.buttons["doneSettings"].click()
    XCTAssertTrue(unavailable.waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["当前没有匹配的日程。可用日历名称或 #标签 设置触发条件。"].exists)

    app.buttons["scheduleSettings"].click()
    XCTAssertTrue(permission.waitForExistence(timeout: 3))
    try Data("denied".utf8).write(to: folder.appendingPathComponent("permission"), options: .atomic)
    let denied = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value CONTAINS %@", "日历权限被拒绝"), object: permission)
    let stateWhileOpen = XCTWaiter.wait(for: [denied], timeout: 3)
    let displayed = permission.value as? String
    app.buttons["doneSettings"].click()
    XCTAssertTrue(unavailable.waitForExistence(timeout: 3))
    XCTAssertEqual(stateWhileOpen, .completed, "Settings before Done: \(displayed ?? "missing")")

    app.buttons["scheduleSettings"].click()
    XCTAssertTrue(permission.waitForExistence(timeout: 3))
    try Data("granted".utf8).write(
      to: folder.appendingPathComponent("permission"), options: .atomic)
    let restored = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "日历权限已授予"), object: permission)
    XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 4), .completed)
    app.buttons["doneSettings"].click()
    XCTAssertTrue(unavailable.waitForNonExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["当前没有匹配的日程。可用日历名称或 #标签 设置触发条件。"].exists)
  }

  func testMainWindowShowsFullName() throws {
    let app = try launchIsolatedApp()
    let window = app.windows["main"]
    XCTAssertTrue(window.waitForExistence(timeout: 4))
    XCTAssertEqual(window.title, "Your time is valuable")
  }

  func testIdleAndProfileOmitTimingGuidanceAndObsoleteCopy() throws {
    let app = try launchIsolatedApp(withSchedule: true)
    let timing = app.staticTexts.matching(
      NSPredicate(format: "value CONTAINS %@", "结束时间须晚于开始时间")
    ).firstMatch
    XCTAssertTrue(app.staticTexts["当前没有匹配的日程。可用日历名称或 #标签 设置触发条件。"].waitForExistence(timeout: 3))
    XCTAssertFalse(timing.exists)
    XCTAssertTrue(
      app.staticTexts["currentEvent"].waitForExistence(timeout: 10),
      "Menu status: \(app.statusItems["ytivStatus"].label)")
    let obsolete = app.staticTexts["当前版本显示专注状态和规则，尚未执行应用或网站拦截。"]
    XCTAssertFalse(obsolete.exists)
    app.staticTexts.matching(
      NSPredicate(format: "value == %@ AND identifier != %@", "面试练习", "currentMode")
    ).firstMatch.click()
    XCTAssertTrue(app.buttons["editProfile"].waitForExistence(timeout: 3))
    XCTAssertFalse(timing.exists)
    XCTAssertFalse(obsolete.exists)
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
    let width = item.frame.width
    XCTAssertGreaterThan(width, 0)
    for _ in 0..<4 {
      let tick = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "label != %@", item.label), object: item)
      XCTAssertEqual(XCTWaiter.wait(for: [tick], timeout: 3), .completed)
      XCTAssertEqual(item.frame.width, width)
    }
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

  func testPickExistingCalendarsAndEditSelection() throws {
    let app = try launchIsolatedApp(calendars: ["日语学习", "工作，面试", "日语学习"])
    app.buttons["createProfile"].click()
    let name = app.textFields["profileName"]
    name.click()
    name.typeText("12345")
    XCTAssertFalse(app.textFields["calendarNames"].exists)
    let choose = app.buttons["pickCalendars"]
    XCTAssertTrue(choose.waitForExistence(timeout: 3))
    choose.click()
    let study = app.checkBoxes["日语学习"]
    let work = app.checkBoxes["工作，面试"]
    XCTAssertTrue(study.waitForExistence(timeout: 3))
    XCTAssertEqual(app.checkBoxes.matching(identifier: "日语学习").count, 1)
    study.click()
    work.click()
    app.buttons["finishCalendarSelection"].click()
    app.buttons["saveProfile"].click()
    XCTAssertTrue(app.staticTexts["日语学习、工作，面试"].waitForExistence(timeout: 3))
    app.buttons["editProfile"].click()
    choose.click()
    XCTAssertTrue(study.waitForExistence(timeout: 3))
    XCTAssertEqual(study.value as? Int, 1)
    XCTAssertEqual(work.value as? Int, 1)
    study.click()
    app.buttons["finishCalendarSelection"].click()
    app.buttons["saveProfile"].click()
    XCTAssertTrue(app.staticTexts["工作，面试"].waitForExistence(timeout: 3))
  }

  func testCalendarPickerWithoutPermissionStillAllowsTags() throws {
    let app = try launchIsolatedApp()
    app.buttons["createProfile"].click()
    app.buttons["pickCalendars"].click()
    XCTAssertTrue(app.staticTexts["calendarPermissionRequired"].waitForExistence(timeout: 3))
    app.buttons["finishCalendarSelection"].click()
    XCTAssertFalse(app.textFields["calendarNames"].exists)
    XCTAssertTrue(app.textFields["tags"].isEnabled)
  }

  func testCalendarPickerExplainsEmptyList() throws {
    let app = try launchIsolatedApp(calendars: [])
    app.buttons["createProfile"].click()
    app.buttons["pickCalendars"].click()
    XCTAssertTrue(app.staticTexts["calendarListEmpty"].waitForExistence(timeout: 3))
  }

  func testEditorShowsRulesAndWarning() throws {
    let app = try launchIsolatedApp()
    app.buttons["createProfile"].click()
    XCTAssertTrue(app.buttons["pickCalendars"].waitForExistence(timeout: 2))
    XCTAssertFalse(app.textFields["calendarNames"].exists)
    XCTAssertTrue(app.textFields["tags"].exists)
    XCTAssertTrue(app.buttons["pickApps"].exists)
    XCTAssertTrue(app.textFields["domains"].exists)
    XCTAssertTrue(app.staticTexts["redirectNotice"].exists)
  }

  func testAllowListPageEditor() throws {
    let app = try launchIsolatedApp(withSchedule: true)
    let row = app.staticTexts.matching(
      NSPredicate(format: "value == %@ AND identifier != %@", "面试练习", "currentMode")
    ).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 4))
    row.click()
    app.buttons["editProfile"].click()
    let pages = app.textViews["allowedPages"]
    XCTAssertTrue(pages.waitForExistence(timeout: 3))
    pages.click()
    let url = "https://www.bilibili.com/video/BV1AbC2De3Fg"
    pages.typeText(url + "/?trackid=demo")
    app.buttons["saveProfile"].click()
    XCTAssertTrue(app.staticTexts[url].waitForExistence(timeout: 3))
    app.buttons["editProfile"].click()
    XCTAssertEqual(pages.value as? String, url)
  }

  func testSettingsExposeSchedulingPermissionChromeAndLoginControls() throws {
    let app = try launchIsolatedApp()
    let settings = app.buttons["scheduleSettings"]
    XCTAssertTrue(settings.waitForExistence(timeout: 3))
    settings.click()
    XCTAssertTrue(app.switches["calendarScheduling"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.staticTexts["calendarPermission"].exists)
    XCTAssertEqual(app.staticTexts["chromeConnection"].value as? String, "未连接")
    XCTAssertTrue(app.staticTexts["chromeCoverage"].exists)
    XCTAssertTrue(app.switches["focusEndConfetti"].exists)
    XCTAssertTrue(app.buttons["previewConfetti"].exists)
    XCTAssertTrue(app.switches["launchAtLogin"].exists)
    app.buttons["doneSettings"].click()
    XCTAssertTrue(app.buttons["createProfile"].isEnabled)
  }

  func testChangeGlobalDurationInSettings() throws {
    let app = try launchIsolatedApp()
    app.buttons["scheduleSettings"].click()
    let picker = app.popUpButtons["accessDuration"]
    XCTAssertTrue(picker.waitForExistence(timeout: 3))
    XCTAssertEqual(picker.value as? String, "3 分钟")
    picker.click()
    app.menuItems["5 分钟"].click()
    app.buttons["doneSettings"].click()
    app.buttons["scheduleSettings"].click()
    XCTAssertEqual(picker.value as? String, "5 分钟")
  }

  func testChromeUnlockPinsTheRequestedSite() throws {
    guard ProcessInfo.processInfo.environment["YTIV_TEST_CHROME"] == "1" else {
      throw XCTSkip("Run npm run test:mac with Chrome for Testing.")
    }
    let app = try launchIsolatedApp(withSchedule: true)
    XCTAssertTrue(app.staticTexts["currentEvent"].waitForExistence(timeout: 12))
    let target = app.staticTexts["blockedTarget"]
    XCTAssertTrue(target.waitForExistence(timeout: 35))
    XCTAssertEqual(target.value as? String, "www.youtube.com")
    XCTAssertFalse(app.textFields["accessHost"].exists)
    let reason = app.textFields["exceptionReason"]
    reason.click()
    reason.typeText("123")
    let center = app.buttons["holdAccess"].coordinate(
      withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.click(forDuration: 31, thenDragTo: center)
    XCTAssertTrue(app.staticTexts["activeGrant"].waitForExistence(timeout: 4))
    // Let the isolated browser receive the grant before teardown.
    sleep(4)
  }

  func testTemporaryAccessRequiresHolding() throws {
    let app = try launchIsolatedApp(withSchedule: true, blockSite: true)
    let open = app.buttons["temporaryAccess"]
    XCTAssertTrue(open.waitForExistence(timeout: 12))
    open.click()
    let site = app.textFields["accessHost"]
    XCTAssertEqual(site.value as? String, "chatgpt.com")
    let hold = app.buttons["holdAccess"]
    XCTAssertFalse(hold.isEnabled)
    let reason = app.textFields["exceptionReason"]
    reason.click()
    reason.typeText("123")
    XCTAssertTrue(hold.isEnabled)
    XCTAssertFalse(app.popUpButtons["accessDuration"].exists)
    hold.click()
    XCTAssertTrue(hold.exists)
    XCTAssertFalse(app.staticTexts["activeGrant"].exists)
    app.buttons["cancelException"].click()
    XCTAssertTrue(open.isEnabled)
  }

  func testEarlyEndCanBeCancelledBeforeConfirmation() throws {
    let app = try launchIsolatedApp(withSchedule: true)
    let open = app.buttons["endSession"]
    XCTAssertTrue(open.waitForExistence(timeout: 12))
    open.click()
    let submit = app.buttons["requestEnd"]
    XCTAssertFalse(submit.isEnabled)
    let reason = app.textFields["endReason"]
    reason.click()
    reason.typeText("123")
    submit.click()
    let confirm = app.buttons["confirmEnd"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 2))
    XCTAssertFalse(confirm.isEnabled)
    app.buttons["cancelEnd"].click()
    XCTAssertTrue(app.staticTexts["currentEvent"].exists)
  }

  func testEarlyEndNeedsAFullMinuteAndManualConfirmation() throws {
    let app = try launchIsolatedApp(withSchedule: true)
    let open = app.buttons["endSession"]
    XCTAssertTrue(open.waitForExistence(timeout: 12))
    open.click()
    let reason = app.textFields["endReason"]
    reason.click()
    reason.typeText("123")
    let began = ContinuousClock.now
    app.buttons["requestEnd"].click()
    let confirm = app.buttons["confirmEnd"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 3))
    XCTAssertFalse(confirm.isEnabled)
    let enabled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "enabled == YES"), object: confirm)
    XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 66), .completed)
    XCTAssertGreaterThanOrEqual(began.duration(to: .now), .seconds(60))
    XCTAssertTrue(app.staticTexts["currentEvent"].exists)
    confirm.click()
    XCTAssertTrue(app.staticTexts["currentEvent"].waitForNonExistence(timeout: 4))
    XCTAssertEqual(app.statusItems["ytivStatus"].label, "Ytiv")
  }

  func testContinuousHoldGrantsWithoutSecondConfirmation() throws {
    let app = try launchIsolatedApp(withSchedule: true, blockSite: true)
    let open = app.buttons["temporaryAccess"]
    XCTAssertTrue(open.waitForExistence(timeout: 12))
    open.click()
    let reason = app.textFields["exceptionReason"]
    reason.click()
    reason.typeText("123")
    let hold = app.buttons["holdAccess"]
    XCTAssertTrue(hold.isEnabled)
    let center = hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    center.click(forDuration: 31, thenDragTo: center)
    XCTAssertTrue(app.staticTexts["activeGrant"].waitForExistence(timeout: 4))
    XCTAssertFalse(hold.exists)
    XCTAssertTrue(app.staticTexts["currentEvent"].exists)
  }

  func testFirstLaunchOffersBrowserSetupAndRemembersRemoval() throws {
    continueAfterFailure = false
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let app = XCUIApplication()
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    app.launchEnvironment["YTIV_UI_TEST_INSTALLATION"] = "1"
    app.launch()
    let later = app.buttons["skipSetup"]
    XCTAssertTrue(later.waitForExistence(timeout: 4))
    XCTAssertTrue(app.buttons["setupCalendar"].exists)
    let instructions = app.staticTexts.matching(
      NSPredicate(format: "value CONTAINS %@", "加载未打包的扩展程序"))
    XCTAssertTrue(instructions.firstMatch.exists)
    XCTAssertTrue(app.buttons["showChromeFolder"].isEnabled)
    let edge = app.buttons["selectEdge"]
    XCTAssertTrue(edge.exists)
    edge.click()
    app.buttons["installIntegration"].click()
    XCTAssertTrue(app.staticTexts["edgeConnection"].waitForExistence(timeout: 3))
    XCTAssertTrue(
      FileManager.default.fileExists(
        atPath: folder.appendingPathComponent(
          "Microsoft Edge/NativeMessagingHosts/local.ytiv.mac.edge.json"
        ).path))
    app.buttons["selectChrome"].click()
    later.click()
    XCTAssertTrue(later.waitForNonExistence(timeout: 2))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["scheduleSettings"].waitForExistence(timeout: 3))
    XCTAssertFalse(later.exists)
    app.buttons["scheduleSettings"].click()
    app.buttons["chromeSetup"].click()
    let remove = app.buttons["removeIntegration"]
    XCTAssertTrue(remove.waitForExistence(timeout: 3))
    remove.click()
    app.buttons["confirmRemoval"].click()
    XCTAssertTrue(remove.waitForNonExistence(timeout: 3))
    app.terminate()
    app.launch()
    app.buttons["scheduleSettings"].click()
    app.buttons["chromeSetup"].click()
    XCTAssertFalse(remove.exists)
    app.buttons["installIntegration"].click()
    XCTAssertTrue(remove.waitForExistence(timeout: 4))
  }

  func testWelcomeOpensCalendarSettingsWithoutPromptingForAccess() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let app = XCUIApplication()
    addTeardownBlock { @MainActor in
      app.terminate()
      try FileManager.default.removeItem(at: folder)
    }
    app.launchEnvironment["YTIV_UI_TEST_DIRECTORY"] = folder.path
    app.launchEnvironment["YTIV_UI_TEST_INSTALLATION"] = "1"
    app.launch()
    let calendar = app.buttons["setupCalendar"]
    XCTAssertTrue(calendar.waitForExistence(timeout: 4))
    calendar.click()
    XCTAssertTrue(app.switches["calendarScheduling"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["calendarPermission"].exists)
  }

  func testChromeStatusFollowsSyncAndTimeoutWhileSettingsStayOpen() throws {
    guard ProcessInfo.processInfo.environment["YTIV_TEST_CONNECTION"] == "1" else {
      throw XCTSkip("Run npm run test:connection with Chrome for Testing.")
    }
    let app = try launchIsolatedApp()
    app.buttons["scheduleSettings"].click()
    let status = app.staticTexts["chromeConnection"]
    XCTAssertTrue(status.waitForExistence(timeout: 3))
    XCTAssertEqual(status.value as? String, "未连接")
    let lastSync = app.staticTexts["chromeLastSync"]
    XCTAssertTrue(lastSync.waitForExistence(timeout: 20))
    XCTAssertEqual(status.value as? String, "已连接")
    let lost = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "已断开"), object: status)
    XCTAssertEqual(XCTWaiter.wait(for: [lost], timeout: 24), .completed)
    XCTAssertTrue(lastSync.exists)
  }
}
