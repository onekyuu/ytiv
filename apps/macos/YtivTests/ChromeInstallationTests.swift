import XCTest

@testable import Ytiv

final class ChromeInstallationTests: XCTestCase {
  private func temporaryRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    addTeardownBlock { try FileManager.default.removeItem(at: root) }
    return root
  }

  private func registration(in root: URL) -> URL {
    root.appendingPathComponent("Google/Chrome/NativeMessagingHosts/local.ytiv.mac.json")
  }

  func testSeparateEdgeRegistrationAndSharedFiles() throws {
    let root = try temporaryRoot()
    let chrome = ChromeInstallation(app: Bundle.main.bundleURL, support: root)
    let edge = ChromeInstallation(app: Bundle.main.bundleURL, support: root, edge: true)
    let target = root.appendingPathComponent(
      "Microsoft Edge/NativeMessagingHosts/local.ytiv.mac.edge.json")
    XCTAssertEqual(try edge.prepare(), .removed)
    try chrome.install()
    try edge.install()
    let manifest =
      try JSONSerialization.jsonObject(with: Data(contentsOf: target)) as? [String: Any]
    XCTAssertEqual(manifest?["name"] as? String, "local.ytiv.mac.edge")
    XCTAssertEqual(manifest?["allowed_origins"] as? [String], [Bridge.extensionOrigin])
    try chrome.remove()
    XCTAssertTrue(FileManager.default.fileExists(atPath: edge.extensionDirectory.path))
    XCTAssertEqual(try chrome.prepare(), .removed)
    try FileManager.default.removeItem(at: target)
    try edge.prepare()
    XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
    try chrome.install()
    try edge.remove()
    XCTAssertTrue(FileManager.default.fileExists(atPath: registration(in: root).path))
    XCTAssertEqual(try edge.prepare(), .removed)
    try Data("other".utf8).write(to: target)
    XCTAssertThrowsError(try edge.install())
    XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "other")
  }

  func testLaunchRegistersEmbeddedHostAndRepairsMissingRegistration() throws {
    let root = try temporaryRoot()
    let app = Bundle.main.bundleURL
    let setup = ChromeInstallation(app: app, support: root)
    let file = registration(in: root)
    try setup.prepare()
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "Missing Chrome registration")
    guard FileManager.default.fileExists(atPath: file.path) else { return }
    let data = try Data(contentsOf: file)
    let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(json["name"] as? String, "local.ytiv.mac")
    XCTAssertEqual(json["type"] as? String, "stdio")
    XCTAssertEqual(
      json["allowed_origins"] as? [String], ["chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"]
    )
    XCTAssertEqual(
      json["path"] as? String, app.appendingPathComponent("Contents/Helpers/YtivHost").path)
    try setup.prepare()
    XCTAssertEqual(try Data(contentsOf: file), data)
    try FileManager.default.removeItem(at: file)
    try setup.prepare()
    XCTAssertEqual(try Data(contentsOf: file), data)
  }

  func testMovedAppCanRepairAndRemovalPersistsWithoutTouchingForeignFiles() throws {
    let root = try temporaryRoot()
    let app = Bundle.main.bundleURL
    let file = registration(in: root)
    try ChromeInstallation(app: app, support: root).prepare()
    let moved = root.appendingPathComponent("Applications/Ytiv.app")
    try FileManager.default.createDirectory(
      at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: app, to: moved)
    let setup = ChromeInstallation(app: moved, support: root)
    try setup.prepare()
    let json = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    XCTAssertEqual(
      json["path"] as? String, moved.appendingPathComponent("Contents/Helpers/YtivHost").path)
    try setup.remove()
    try setup.prepare()
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    let other = Data("external registration".utf8)
    try other.write(to: file)
    XCTAssertThrowsError(try ChromeInstallation(app: app, support: root).remove())
    XCTAssertEqual(try Data(contentsOf: file), other)
  }

  func testExportAndUpgradeKeepSettingsAndRemoveOnlyManagedFiles() throws {
    let root = try temporaryRoot()
    let manager = FileManager.default
    let app = root.appendingPathComponent("Ytiv.app")
    try manager.copyItem(at: Bundle.main.bundleURL, to: app)
    let setup = ChromeInstallation(app: app, support: root)
    let folder = root.appendingPathComponent("Ytiv/ChromeExtension")
    let settings = root.appendingPathComponent("Ytiv/settings.json")
    try manager.createDirectory(
      at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
    let original = Data("my profiles".utf8)
    try original.write(to: settings)
    try setup.prepare()
    let worker = folder.appendingPathComponent("worker.js")
    XCTAssertTrue(manager.fileExists(atPath: worker.path), "Extension not exported")
    guard manager.fileExists(atPath: worker.path) else { return }
    let source = app.appendingPathComponent("Contents/Resources/ChromeExtension")
    XCTAssertEqual(
      try Data(contentsOf: worker), try Data(contentsOf: source.appendingPathComponent("worker.js"))
    )
    try manager.removeItem(at: worker)
    try setup.prepare()
    XCTAssertTrue(manager.fileExists(atPath: worker.path))
    let replacement = Data("// new build".utf8)
    try replacement.write(to: source.appendingPathComponent("worker.js"))
    let manifest = source.appendingPathComponent("manifest.json")
    var updated = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
    updated["version"] = "1.2.3"
    try JSONSerialization.data(withJSONObject: updated).write(to: manifest)
    try setup.prepare()
    XCTAssertEqual(try Data(contentsOf: worker), replacement)
    XCTAssertEqual(
      try Data(contentsOf: folder.appendingPathComponent("manifest.json")),
      try Data(contentsOf: manifest))
    try setup.remove()
    XCTAssertFalse(manager.fileExists(atPath: folder.path))
    XCTAssertFalse(manager.fileExists(atPath: registration(in: root).path))
    XCTAssertEqual(try Data(contentsOf: settings), original)
    try setup.prepare()
    XCTAssertFalse(manager.fileExists(atPath: folder.path))
    try setup.install()
    XCTAssertTrue(manager.fileExists(atPath: worker.path))
  }

  func testFailedRegistrationLeavesNoUnmanagedExportAndConflictsKeepOriginalData() throws {
    let root = try temporaryRoot()
    let setup = ChromeInstallation(app: Bundle.main.bundleURL, support: root)
    let blocked = root.appendingPathComponent("Google")
    try Data("not a directory".utf8).write(to: blocked)
    XCTAssertThrowsError(try setup.prepare())
    XCTAssertFalse(FileManager.default.fileExists(atPath: setup.extensionDirectory.path))
    try FileManager.default.removeItem(at: blocked)
    try setup.prepare()
    let worker = setup.extensionDirectory.appendingPathComponent("worker.js")
    let custom = Data("// custom edits".utf8)
    try custom.write(to: worker)
    XCTAssertThrowsError(try setup.install())
    XCTAssertThrowsError(try setup.remove())
    XCTAssertEqual(try Data(contentsOf: worker), custom)
    XCTAssertTrue(FileManager.default.fileExists(atPath: registration(in: root).path))
  }

  func testFinderMetadataDoesNotBlockUpdatesAndUnrecognizedDirectoriesArePreserved() throws {
    let root = try temporaryRoot()
    let setup = ChromeInstallation(app: Bundle.main.bundleURL, support: root)
    let folder = setup.extensionDirectory
    let manager = FileManager.default
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let note = folder.appendingPathComponent("notes")
    try Data("other".utf8).write(to: note)
    XCTAssertThrowsError(try setup.prepare())
    XCTAssertTrue(manager.fileExists(atPath: note.path))
    try manager.removeItem(at: folder)
    try setup.prepare()
    try Data("Finder".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
    try setup.prepare()
    try setup.remove()
    XCTAssertFalse(manager.fileExists(atPath: registration(in: root).path))
  }

  @MainActor
  func testChangedBundledExtensionReopensGuideOnceAndMountedCopyCannotInstall() throws {
    let root = try temporaryRoot()
    let app = root.appendingPathComponent("Ytiv.app")
    try FileManager.default.copyItem(at: Bundle.main.bundleURL, to: app)
    let preview = ChromeSetup(app: app, support: root, canInstall: false)
    XCTAssertTrue(preview.showWelcome)
    XCTAssertFalse(FileManager.default.fileExists(atPath: registration(in: root).path))
    XCTAssertTrue(ChromeSetup(app: app, support: root, canInstall: true).showWelcome)
    XCTAssertFalse(ChromeSetup(app: app, support: root, canInstall: true).showWelcome)
    try Data("// updated".utf8).write(
      to: app.appendingPathComponent("Contents/Resources/ChromeExtension/worker.js"))
    XCTAssertTrue(
      ChromeSetup(app: app, support: root, canInstall: true).showWelcome,
      "Explain reloading after update")
    XCTAssertFalse(ChromeSetup(app: app, support: root, canInstall: true).showWelcome)
  }

  func testReplacedRegistrationSymlinkIsNotOwnedEvenWhenContentsMatch() throws {
    let root = try temporaryRoot()
    let setup = ChromeInstallation(app: Bundle.main.bundleURL, support: root)
    try setup.prepare()
    let registration = registration(in: root)
    let saved = root.appendingPathComponent("unmanaged.json")
    let manager = FileManager.default
    try manager.moveItem(at: registration, to: saved)
    try manager.createSymbolicLink(at: registration, withDestinationURL: saved)
    XCTAssertThrowsError(try setup.remove())
    XCTAssertTrue(manager.fileExists(atPath: registration.path))
    XCTAssertTrue(manager.fileExists(atPath: setup.extensionDirectory.path))
  }
}
