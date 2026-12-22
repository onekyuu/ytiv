import FocusCore
import XCTest

final class SettingsFileTests: XCTestCase {
  private func temporaryFile() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: directory) }
    return directory.appendingPathComponent("Ytiv/settings.json")
  }

  func testReopenRestoresOrderAndGlobalSettings() throws {
    let url = try temporaryFile()
    let file = SettingsFile(url: url)
    var settings = try file.load()
    XCTAssertTrue(settings.profiles.isEmpty)
    XCTAssertEqual(settings.temporaryAccessMinutes, 3)
    settings.temporaryAccessMinutes = 5
    var profile = FocusProfile(name: "日语面试")
    profile.tags = ["#jp"]
    profile.calendars = ["日语学习"]
    profile.appIDs = ["io.mpv"]
    profile.applicationMode = .allow
    profile.websiteMode = .block
    profile.domains = ["youtube.com"]
    settings.profiles = [profile.duplicate(), profile, FocusProfile(name: "草稿")]
    try file.save(settings)
    XCTAssertEqual(try SettingsFile(url: url).load(), settings)
  }

  func testAllowedPagesSurviveReloadWithoutGrantingWholeHost() throws {
    let url = try temporaryFile()
    let file = SettingsFile(url: url)
    var settings = FocusSettings()
    var profile = FocusProfile(name: "阅读")
    profile.websiteMode = .allow
    settings.profiles = [profile]
    try file.save(settings)
    XCTAssertNil(try file.load().profiles[0].allowedPages)
    let page = "https://example.org/Docs?id=12"
    profile.allowedPages = [page]
    settings.profiles = [profile]
    try file.save(settings)
    let loaded = try file.load().profiles[0]
    XCTAssertEqual(loaded.duplicate().allowedPages, [page])
    XCTAssertFalse(loaded.permitsWebsite("example.org"))
    for invalid in [[page, page], ["example.org"], [page + "&trackid=x"]] {
      settings.profiles[0].allowedPages = invalid
      XCTAssertThrowsError(try file.save(settings))
    }
    XCTAssertEqual(try file.load().profiles, [loaded])
  }

  func testCorruptionBlocksOverwrite() throws {
    let url = try temporaryFile()
    let file = SettingsFile(url: url)
    try file.save(FocusSettings())
    let damaged = Data("invalid".utf8)
    try damaged.write(to: url)
    XCTAssertThrowsError(try file.load())
    XCTAssertThrowsError(try file.save(FocusSettings()))
    XCTAssertEqual(try Data(contentsOf: url), damaged)
  }

  func testInvalidSettingsNeverReplaceGoodData() throws {
    let url = try temporaryFile()
    let file = SettingsFile(url: url)
    let good = FocusSettings()
    try file.save(good)
    let profile = FocusProfile(name: "学习")
    var invalid = good
    invalid.profiles = [profile, profile]
    XCTAssertThrowsError(try file.save(invalid))
    invalid.profiles = [profile]
    invalid.temporaryAccessMinutes = 0
    XCTAssertThrowsError(try file.save(invalid))
    invalid.temporaryAccessMinutes = 3
    for domain in [
      "", "https://youtube.com/watch", ".com", "foo..com", "-bad.com", "youtube.com:80",
    ] {
      invalid.profiles[0].domains = [domain]
      XCTAssertThrowsError(try file.save(invalid), domain)
    }
    invalid.profiles[0].domains = []
    invalid.profiles[0].tags = ["no hash"]
    XCTAssertThrowsError(try file.save(invalid))
    invalid.profiles[0].tags = []
    invalid.profiles[0].name = "  "
    XCTAssertThrowsError(try file.save(invalid))
    XCTAssertEqual(try file.load(), good)
  }

  func testLegacyTagCanBeEditedWithoutLosingOtherSettings() throws {
    let url = try temporaryFile()
    let file = SettingsFile(url: url)
    var profile = FocusProfile(name: "学习")
    profile.tags = ["#jp,test", "#good"]
    var settings = FocusSettings()
    settings.profiles = [profile]
    XCTAssertThrowsError(try file.save(settings))
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(settings).write(to: url)
    var loaded = try file.load()
    loaded.temporaryAccessMinutes = 5
    try file.save(loaded)
    XCTAssertEqual(try file.load().profiles[0].tags, profile.tags)
    loaded.profiles[0].tags = ["#good"]
    try file.save(loaded)
    XCTAssertEqual(try file.load(), loaded)
  }
}
