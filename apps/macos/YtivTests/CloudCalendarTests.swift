import FocusCore
import XCTest

@testable import Ytiv

final class CloudCalendarTests: XCTestCase {
  @MainActor
  func testCorruptSelectionNeverFallsBackToLegacyAppleSwitch() throws {
    let directory = try temporaryDirectory()
    let file = directory.appendingPathComponent("calendar-source.json")
    let original = Data(
      #"{"version":1,"selectedSource":"google","enabled":true,"connections":{},"pendingDeletion":[]}"#
        .utf8)
    try original.write(to: file)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
    defaults.setVolatileDomain(
      [CalendarAccess.preferenceKey: true], forName: UserDefaults.argumentDomain)
    let sources = CalendarSources(directory: directory, defaults: defaults)
    XCTAssertTrue(sources.loadFailed)
    XCTAssertFalse(sources.enabled)
    XCTAssertNil(sources.selectedSource)
    sources.setEnabled(true)
    XCTAssertEqual(try Data(contentsOf: file), original)
  }

  private let connectionID = UUID()

  func testOccurrenceIDsAreScopedToResourceAndDeduplicated() throws {
    let window = CalendarWindow(start: start)
    let input = event("b/c", -1, 60)
    let first = window.events([input, input], connectionID: connectionID, resourceID: "a")
    XCTAssertEqual(first.count, 1)
    let key = try XCTUnwrap(first.first?.id)
    XCTAssertEqual(
      key,
      window.events([event("b/c", 10, 70)], connectionID: connectionID, resourceID: "a").first?.id)
    XCTAssertNotEqual(
      key, window.events([input], connectionID: connectionID, resourceID: "other").first?.id)
    XCTAssertNotEqual(
      key,
      window.events([event("c", -1, 60)], connectionID: connectionID, resourceID: "a/b").first?.id)
  }

  private let start = Date(timeIntervalSince1970: 1_800_000_000)
  private func event(_ id: String, _ from: TimeInterval, _ to: TimeInterval) -> FocusEvent {
    FocusEvent(
      id: id, title: id, notes: "", calendarName: "学习",
      start: start.addingTimeInterval(from), end: start.addingTimeInterval(to),
      isAllDay: false, isCancelled: false)
  }

  func testWindowIncludesOnlyOverlappingIntervals() {
    let events = CalendarWindow(start: start).events(
      [
        event("ongoing", -86400, 1), event("ended", -10, 0), event("later", 604800, 605000),
        event("reversed", 50, 20), event("empty", 1, 1),
      ], connectionID: connectionID, resourceID: "学习")
    XCTAssertEqual(events.map(\.title), ["ongoing"])
  }

  @MainActor
  func testRestoresSelectedResourceByID() async throws {
    let dir = try temporaryDirectory()
    let store = CalendarKeychain(service: "local.ytiv.tests." + UUID().uuidString)
    let sources = CalendarSources(directory: dir, credentials: CalendarCredentials(store: store))
    let resources = [("id-a", "学习"), ("id-b", "学习")]
    try await sources.connect(
      .google, token: CalendarToken(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture),
      resourceIDs: [resources[1].0])
    let selected = try XCTUnwrap(sources.connection(for: .google))
    defer { try? store.delete(selected.id) }
    XCTAssertEqual(selected.resourceIDs, ["id-b"])
    sources.setEnabled(true)
    let restored = CalendarSources(directory: dir)
    XCTAssertEqual(restored.selectedSource, .google)
    XCTAssertFalse(restored.appleEnabled)
    XCTAssertEqual(restored.connection(for: .google), selected)
  }

  func testOfflineFixtures() throws {
    let folder = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("fixtures/calendars")
    func fixture(_ name: String) throws -> [String: Any] {
      let data = try Data(contentsOf: folder.appendingPathComponent(name + ".json"))
      return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    let expected = try fixture("expected")
    let ids = try XCTUnwrap(expected["instances"] as? [String: String])
    for (provider, field) in [("google", "items"), ("outlook", "value"), ("notion", "results")] {
      let events = try XCTUnwrap(try fixture(provider)[field] as? [[String: Any]])
      XCTAssertEqual(events.count, 1)
      XCTAssertEqual(events.first?["id"] as? String, try XCTUnwrap(ids[provider]))
    }
  }

  @MainActor
  func testMigratesApplePreferenceOnceWithoutChangingProfiles() throws {
    for enabled in [true, false] {
      let directory = try temporaryDirectory()
      let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
      defaults.setVolatileDomain(
        [CalendarAccess.preferenceKey: enabled], forName: UserDefaults.argumentDomain)
      let profiles = directory.appendingPathComponent("settings.json")
      let original = Data(#"{"profiles":[],"temporaryAccessMinutes":5}"#.utf8)
      try original.write(to: profiles)
      let first = CalendarSources(directory: directory, defaults: defaults)
      XCTAssertEqual(first.selectedSource, .apple)
      XCTAssertEqual(first.enabled, enabled)
      defaults.setVolatileDomain(
        [CalendarAccess.preferenceKey: !enabled], forName: UserDefaults.argumentDomain)
      let next = CalendarSources(directory: directory, defaults: defaults)
      XCTAssertEqual(next.enabled, enabled)
      XCTAssertEqual(try Data(contentsOf: profiles), original)
    }
  }

  private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: url) }
    return url
  }
}
