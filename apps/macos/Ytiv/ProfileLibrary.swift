import FocusCore
import SwiftUI

@MainActor
@Observable
final class ProfileLibrary {
  private let file: SettingsFile
  private var settings = FocusSettings()
  private(set) var loadFailed = false
  var errorMessage: String?
  var draft: FocusProfile?
  var selection: UUID?

  var profiles: [FocusProfile] { settings.profiles }
  var accessMinutes: Int { settings.temporaryAccessMinutes }
  @discardableResult
  func setAccessMinutes(_ minutes: Int) -> Bool {
    guard minutes > 0 else { return false }
    var updated = settings
    updated.temporaryAccessMinutes = minutes
    return persist(updated)
  }
  var selected: FocusProfile? { profiles.first { $0.id == selection } }

  init(url: URL) {
    file = SettingsFile(url: url)
    reload()
  }

  func reload() {
    do {
      settings = try file.load()
      selection = profiles.first?.id
      loadFailed = false
      errorMessage = nil
    } catch {
      loadFailed = true
      errorMessage = "无法读取配置。原文件已保留，请检查后重新载入。\n\(file.url.path)"
    }
  }

  func create() { draft = FocusProfile(name: "") }
  func edit(_ profile: FocusProfile) { draft = profile }
  func cancel() {
    draft = nil
    errorMessage = nil
  }

  func save(_ profile: FocusProfile) {
    var updated = profiles
    if let index = updated.firstIndex(where: { $0.id == profile.id }) {
      updated[index] = profile
    } else {
      updated.append(profile)
    }
    if persist(updated) {
      selection = profile.id
      draft = nil
    }
  }

  @discardableResult
  private func persist(_ profiles: [FocusProfile]) -> Bool {
    var updated = settings
    updated.profiles = profiles
    return persist(updated)
  }

  private func persist(_ updated: FocusSettings) -> Bool {
    guard !loadFailed else { return false }
    do {
      try file.save(updated)
      settings = updated
      errorMessage = nil
      return true
    } catch {
      errorMessage = "未能保存更改，原配置未替换。请检查文件或输入内容。\n\(file.url.path)"
      return false
    }
  }

  func duplicate(_ profile: FocusProfile) { save(profile.duplicate()) }

  func setEnabled(_ enabled: Bool, id: UUID) {
    var updated = profiles
    guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
    updated[index].isEnabled = enabled
    persist(updated)
  }

  func move(from offsets: IndexSet, to destination: Int) {
    var updated = profiles
    updated.move(fromOffsets: offsets, toOffset: destination)
    persist(updated)
  }

  func remove(_ id: UUID) {
    let remaining = profiles.filter { $0.id != id }
    if persist(remaining), selection == id { selection = remaining.first?.id }
  }
}
