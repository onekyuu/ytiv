import Foundation

public struct SettingsFile {
  public let url: URL
  public init(url: URL) { self.url = url }

  public func load() throws -> FocusSettings {
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch CocoaError.fileReadNoSuchFile {
      return FocusSettings()
    }
    let settings = try JSONDecoder().decode(FocusSettings.self, from: data)
    try settings.validate()
    return settings
  }

  public func save(_ settings: FocusSettings) throws {
    // The file may have changed since the editor was opened.
    let previous = try load()
    try settings.validate(previous: previous)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(settings).write(to: url, options: .atomic)
  }
}
