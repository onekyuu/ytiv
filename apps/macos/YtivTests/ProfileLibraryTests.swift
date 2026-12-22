import FocusCore
import XCTest

@testable import Ytiv

@MainActor
final class ProfileLibraryTests: XCTestCase {
  private func location() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory.appendingPathComponent("settings.json")
  }

  func testCreateEditAndCancelDraft() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    library.create()
    var draft = try XCTUnwrap(library.draft)
    draft.name = "新模式"
    library.save(draft)
    XCTAssertEqual(library.profiles.map(\.name), ["新模式"])
    XCTAssertNil(library.draft)
    XCTAssertEqual(library.selection, draft.id)
    library.edit(draft)
    library.draft?.name = "放弃修改"
    library.cancel()
    XCTAssertEqual(library.profiles.first?.name, "新模式")
    library.edit(draft)
    draft.name = "阅读"
    library.save(draft)
    XCTAssertEqual(ProfileLibrary(url: url).profiles.map(\.name), ["阅读"])
  }

  func testDuplicateToggleReorderAndRemove() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    let original = FocusProfile(name: "阅读")
    library.save(original)
    library.duplicate(original)
    let copy = try XCTUnwrap(library.selected)
    XCTAssertFalse(copy.isEnabled)
    XCTAssertNotEqual(copy.id, original.id)
    library.setEnabled(true, id: copy.id)
    library.move(from: [1], to: 0)
    let reopened = ProfileLibrary(url: url)
    XCTAssertEqual(reopened.profiles.map(\.id), [copy.id, original.id])
    XCTAssertTrue(reopened.profiles[0].isEnabled)
    reopened.setEnabled(false, id: copy.id)
    XCTAssertFalse(reopened.profiles[0].isEnabled)
    reopened.remove(copy.id)
    XCTAssertEqual(reopened.selected, original)
    XCTAssertEqual(ProfileLibrary(url: url).profiles, [original])
  }

  func testCalendarSelectionPreservesCompleteNamesAndLegacyEntries() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    var profile = FocusProfile(name: "面试")
    profile.calendars = ["学习，复习", "Work, Personal", "旧日历"]
    var fields = ProfileFields(profile: profile)
    XCTAssertEqual(fields.value.calendars, profile.calendars)
    fields.profile.calendars.append("运动")
    library.save(fields.value)
    let saved = try XCTUnwrap(ProfileLibrary(url: url).selected)
    XCTAssertEqual(saved.calendars, ["学习，复习", "Work, Personal", "旧日历", "运动"])
    XCTAssertEqual(ProfileFields(profile: saved).value.calendars, saved.calendars)
  }

  func testInterviewFormRoundTrip() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    var fields = ProfileFields(profile: FocusProfile(name: "日语面试"))
    fields.profile.calendars = ["日语学习"]
    fields.tagText = "#jp"
    fields.profile.applicationMode = .allow
    fields.profile.appIDs = ["md.obsidian", "org.mpz-player.mpz", "io.mpv", "com.google.Chrome"]
    fields.profile.websiteMode = .allow
    fields.domainText = " ChatGPT.com "
    library.save(fields.value)
    let reopened = ProfileLibrary(url: url)
    let saved = try XCTUnwrap(reopened.selected)
    let editor = ProfileFields(profile: saved)
    XCTAssertEqual(editor.profile.calendars, ["日语学习"])
    XCTAssertEqual(editor.value.calendars, ["日语学习"])
    XCTAssertEqual(editor.tagText, "#jp")
    XCTAssertEqual(editor.domainText, "chatgpt.com")
    XCTAssertEqual(
      saved.appIDs, ["md.obsidian", "org.mpz-player.mpz", "io.mpv", "com.google.Chrome"])
    XCTAssertEqual(saved.applicationMode, .allow)
    XCTAssertEqual(saved.websiteMode, .allow)
    XCTAssertEqual(saved.name, "日语面试")
  }

  func testPageFieldOnlyEditsAllowList() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    var fields = ProfileFields(profile: FocusProfile(name: "写作"))
    fields.profile.websiteMode = .allow
    fields.domainText = "Example.org"
    let page = "https://www.bilibili.com/video/BV1AbC2De3Fg"
    fields.pageText = page + "/?trackid=demo\n" + page + "?p=2"
    XCTAssertNotNil(fields.value.validationIssue)
    fields.pageText = page + "/?p=2\nhttps://example.net/A?x=a,b"
    library.save(fields.value)
    let saved = try XCTUnwrap(ProfileLibrary(url: url).selected)
    XCTAssertEqual(saved.domains, ["example.org"])
    XCTAssertEqual(saved.allowedPages, [page, "https://example.net/A?x=a,b"])
    var editor = ProfileFields(profile: saved)
    XCTAssertEqual(editor.pageText, page + "\nhttps://example.net/A?x=a,b")
    editor.profile.websiteMode = .block
    XCTAssertEqual(editor.value.allowedPages, saved.allowedPages)
    editor.domainText = page
    XCTAssertNotNil(editor.value.validationIssue)
  }

  func testPickedApplicationsUseBundleIDsAndRejectInvalidURLs() throws {
    var fields = ProfileFields(profile: FocusProfile(name: "应用"))
    let app = Bundle.main.bundleURL
    let invalid = FileManager.default.temporaryDirectory.appendingPathComponent("missing.app")
    let rejected = fields.addApplications([app, app, invalid])
    XCTAssertEqual(rejected, ["missing.app"])
    XCTAssertEqual(fields.value.appIDs, ["local.ytiv.mac"])
  }

  func testFailedWritePreservesDraftAndSuccessfulRetryClearsError() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    library.create()
    var draft = try XCTUnwrap(library.draft)
    draft.name = "阅读"
    try Data("damaged".utf8).write(to: url)
    library.save(draft)
    XCTAssertTrue(library.profiles.isEmpty)
    XCTAssertNotNil(library.draft)
    XCTAssertNotNil(library.errorMessage)
    try FileManager.default.removeItem(at: url)
    library.save(draft)
    XCTAssertNil(library.errorMessage)
    XCTAssertEqual(library.profiles, [draft])
  }

  func testGlobalAccessDurationSurvivesModeChangesAndRelaunch() throws {
    let url = try location()
    let library = ProfileLibrary(url: url)
    XCTAssertEqual(library.accessMinutes, 3)
    let first = FocusProfile(name: "面试")
    library.save(first)
    library.setAccessMinutes(5)
    library.save(FocusProfile(name: "阅读"))
    library.selection = first.id
    XCTAssertEqual(library.accessMinutes, 5)
    let restored = ProfileLibrary(url: url)
    XCTAssertEqual(restored.accessMinutes, 5)
    XCTAssertEqual(restored.profiles.count, 2)
    restored.setAccessMinutes(17)
    XCTAssertEqual(ProfileLibrary(url: url).accessMinutes, 17)
    restored.setAccessMinutes(0)
    XCTAssertEqual(restored.accessMinutes, 17)
  }
}
