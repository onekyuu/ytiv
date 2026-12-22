import CryptoKit
import Foundation

struct ChromeInstallation {
  let app: URL
  let support: URL
  var edge = false

  private struct Receipt: Codable {
    var hostPath: String?
    var edgePath: String?
    var hasRegistration: Bool { hostPath != nil || edgePath != nil }
    var files: [String: Data] = [:]
  }

  private var host: URL { app.appendingPathComponent("Contents/Helpers/YtivHost") }
  private var directory: URL { support.appendingPathComponent("Ytiv") }
  private var receipt: URL { directory.appendingPathComponent("chrome-installation.json") }
  private var hostName: String { edge ? Bridge.hostName + ".edge" : Bridge.hostName }
  private var registeredPath: WritableKeyPath<Receipt, String?> { edge ? \.edgePath : \.hostPath }

  private var registration: URL {
    let browser = edge ? "Microsoft Edge" : "Google/Chrome"
    return support.appendingPathComponent("\(browser)/NativeMessagingHosts/\(hostName).json")
  }

  enum Result { case installed, updated, unchanged, removed }

  var extensionDirectory: URL { directory.appendingPathComponent("ChromeExtension") }
  private var source: URL { app.appendingPathComponent("Contents/Resources/ChromeExtension") }

  @discardableResult
  func prepare() throws -> Result {
    let previous = try loadReceipt()
    if previous?[keyPath: registeredPath] == nil && (edge || previous != nil) { return .removed }
    return try install(previous: previous)
  }

  @discardableResult
  func install() throws -> Result {
    try install(previous: loadReceipt())
  }

  private func install(previous: Receipt?) throws -> Result {
    let manager = FileManager.default
    guard manager.isExecutableFile(atPath: host.path) else { throw CocoaError(.fileNoSuchFile) }
    let current = try ownedRegistration(previous)
    let expected = try manifest(path: host.path)
    let files = try inventory(source)
    guard files["manifest.json"] != nil, files["worker.js"] != nil else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let installed = try installedFiles(previous)
    try manager.createDirectory(
      at: registration.deletingLastPathComponent(), withIntermediateDirectories: true)
    if current != expected {
      try expected.write(to: registration, options: current == nil ? .withoutOverwriting : .atomic)
    }
    var updated = previous ?? Receipt()
    updated[keyPath: registeredPath] = host.path
    updated.files = files
    do {
      if installed != files {
        try exportExtension(receipt: updated)
      } else if previous?[keyPath: registeredPath] != host.path {
        try save(updated)
      }
    } catch {
      if current != expected, try Data(contentsOf: registration) == expected {
        if let current {
          try current.write(to: registration, options: .atomic)
        } else {
          try manager.removeItem(at: registration)
        }
      }
      throw error
    }
    if previous?[keyPath: registeredPath] == nil { return .installed }
    return installed != files ? .updated : .unchanged
  }

  func remove() throws {
    let previous = try loadReceipt()
    let current = try ownedRegistration(previous)
    var updated = previous ?? Receipt()
    updated[keyPath: registeredPath] = nil
    if !updated.hasRegistration, try installedFiles(previous) != nil {
      try FileManager.default.removeItem(at: extensionDirectory)
    }
    if current != nil {
      try FileManager.default.removeItem(at: registration)
    }
    if !updated.hasRegistration { updated.files = [:] }
    try save(updated)
  }

  private func inventory(_ url: URL) throws -> [String: Data] {
    let manager = FileManager.default
    guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
      throw CocoaError(.fileWriteFileExists)
    }
    let items = try manager.contentsOfDirectory(
      at: url, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    var files = [String: Data]()
    for item in items where item.lastPathComponent != ".DS_Store" {
      let values = try item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
      guard values.isRegularFile == true, values.isSymbolicLink == false else {
        throw CocoaError(.fileWriteFileExists)
      }
      files[item.lastPathComponent] = Data(SHA256.hash(data: try Data(contentsOf: item)))
    }
    return files
  }

  private func installedFiles(_ previous: Receipt?) throws -> [String: Data]? {
    guard FileManager.default.fileExists(atPath: extensionDirectory.path) else { return nil }
    let files = try inventory(extensionDirectory)
    guard let previous, previous.hasRegistration,
      files.allSatisfy({ previous.files[$0.key] == $0.value })
    else {
      throw CocoaError(
        .fileWriteFileExists, userInfo: [NSFilePathErrorKey: extensionDirectory.path])
    }
    return files
  }

  private func exportExtension(receipt updated: Receipt) throws {
    let manager = FileManager.default
    try manager.createDirectory(at: directory, withIntermediateDirectories: true)
    let staging = directory.appendingPathComponent(UUID().uuidString)
    try manager.copyItem(at: source, to: staging)
    defer { try? manager.removeItem(at: staging) }
    let backup = directory.appendingPathComponent(UUID().uuidString)
    let replacing = manager.fileExists(atPath: extensionDirectory.path)
    if replacing { try manager.moveItem(at: extensionDirectory, to: backup) }
    do {
      try manager.moveItem(at: staging, to: extensionDirectory)
      do { try save(updated) } catch {
        try manager.moveItem(at: extensionDirectory, to: staging)
        throw error
      }
    } catch {
      if replacing { try manager.moveItem(at: backup, to: extensionDirectory) }
      throw error
    }
    if replacing { try manager.removeItem(at: backup) }
  }

  private func loadReceipt() throws -> Receipt? {
    do {
      return try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: receipt))
    } catch CocoaError.fileReadNoSuchFile { return nil }
  }

  private func save(_ value: Receipt) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: receipt, options: .atomic)
  }

  private func manifest(path: String) throws -> Data {
    try JSONSerialization.data(
      withJSONObject: [
        "name": hostName, "description": "Ytiv for macOS", "type": "stdio",
        "path": path, "allowed_origins": [Bridge.extensionOrigin],
      ], options: .sortedKeys)
  }

  // A matching filename alone is not proof of ownership.
  private func ownedRegistration(_ previous: Receipt?) throws -> Data? {
    guard FileManager.default.fileExists(atPath: registration.path) else { return nil }
    let attributes = try registration.resourceValues(forKeys: [
      .isRegularFileKey, .isSymbolicLinkKey,
    ])
    guard attributes.isRegularFile == true, attributes.isSymbolicLink == false,
      let path = previous?[keyPath: registeredPath]
    else {
      throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: registration.path])
    }
    let data = try Data(contentsOf: registration)
    guard try manifest(path: path) == data else {
      throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: registration.path])
    }
    return data
  }
}
