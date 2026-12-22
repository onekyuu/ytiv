import FocusCore
import XCTest

final class ProfileTests: XCTestCase {
  func testSharedAllowedPages() throws {
    struct Example: Decodable {
      let url: String
      let expected: String?
    }
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../fixtures/allowed-pages.json")
    let examples = try JSONDecoder().decode([Example].self, from: Data(contentsOf: file))
    XCTAssertFalse(examples.isEmpty)
    for example in examples {
      XCTAssertEqual(FocusProfile.allowedPage(example.url), example.expected, example.url)
    }
  }

  func testCanKeepProfileWithoutTriggers() {
    var settings = FocusSettings()
    let profile = FocusProfile(name: "未配置")
    settings.profiles.append(profile)
    XCTAssertEqual(settings.profiles.first?.name, "未配置")
    XCTAssertTrue(profile.tags.isEmpty)
    XCTAssertTrue(profile.calendars.isEmpty)
  }

  func testCopyIsDisabledAndIndependent() {
    var original = FocusProfile(name: "日语面试")
    original.tags = ["#jp"]
    original.calendars = ["日语学习"]
    original.appIDs = ["md.obsidian"]
    original.domains = ["chatgpt.com"]
    original.applicationMode = .allow
    original.websiteMode = .block
    var copy = original.duplicate()
    XCTAssertNotEqual(copy.id, original.id)
    XCTAssertFalse(copy.isEnabled)
    XCTAssertEqual(copy.name, "日语面试 副本")
    XCTAssertEqual(copy.calendars, original.calendars)
    XCTAssertEqual(copy.tags, original.tags)
    XCTAssertEqual(copy.appIDs, original.appIDs)
    XCTAssertEqual(copy.applicationMode, .allow)
    XCTAssertEqual(copy.websiteMode, .block)
    XCTAssertEqual(copy.domains, ["chatgpt.com"])
    copy.domains.removeAll()
    XCTAssertEqual(original.domains, ["chatgpt.com"])
    XCTAssertTrue(original.isEnabled)
  }

  func testSharedDomainRules() throws {
    struct Example: Decodable {
      let mode: ListMode
      let domains: [String]
      let host: String
      let allowed: Bool
    }
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../fixtures/domain-rules.json")
    let examples = try JSONDecoder().decode([Example].self, from: Data(contentsOf: url))
    XCTAssertFalse(examples.isEmpty)
    for example in examples {
      var profile = FocusProfile(name: "Web")
      profile.websiteMode = example.mode
      profile.domains = example.domains
      XCTAssertEqual(
        profile.permits(appID: "com.google.Chrome", host: example.host),
        example.allowed, example.host)
    }
  }

  func testSitePermissionCannotBypassApplicationRules() {
    var profile = FocusProfile(name: "面试")
    let chrome = "com.google.Chrome"
    profile.appIDs = [chrome]
    profile.websiteMode = .allow
    profile.domains = ["chatgpt.com"]
    profile.applicationMode = .block
    XCTAssertFalse(profile.permits(appID: chrome, host: "chatgpt.com"))
    XCTAssertTrue(profile.permits(appID: "io.mpv"))
    profile.applicationMode = .allow
    XCTAssertFalse(profile.permits(appID: "io.mpv"))
    XCTAssertTrue(profile.permits(appID: chrome))
    XCTAssertFalse(profile.permits(appID: chrome, host: "youtube.com"))
    profile.applicationMode = .unrestricted
    XCTAssertTrue(profile.permits(appID: chrome, host: "chatgpt.com"))
  }
}
