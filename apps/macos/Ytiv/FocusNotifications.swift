import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class FocusNotifications: NSObject, UNUserNotificationCenterDelegate {
  private let defaults: UserDefaults
  private let authorize: () async throws -> Bool
  private let deliver: (UNNotificationRequest) async throws -> Void
  var enabled: Bool { didSet { defaults.set(enabled, forKey: "focusEndNotifications") } }
  var sound: Bool { didSet { defaults.set(sound, forKey: "focusEndSound") } }
  var switches: Bool { didSet { defaults.set(switches, forKey: "focusSwitchNotifications") } }
  var confettiEnabled: Bool { didSet { defaults.set(confettiEnabled, forKey: "focusEndConfetti") } }
  private(set) var issue: String?

  let celebration = FocusCelebration()

  init(
    defaults: UserDefaults,
    authorize: @escaping () async throws -> Bool,
    deliver: @escaping (UNNotificationRequest) async throws -> Void
  ) {
    self.defaults = defaults
    self.authorize = authorize
    self.deliver = deliver
    enabled = defaults.object(forKey: "focusEndNotifications") as? Bool ?? true
    sound = defaults.object(forKey: "focusEndSound") as? Bool ?? true
    switches = defaults.object(forKey: "focusSwitchNotifications") as? Bool ?? true
    confettiEnabled = defaults.object(forKey: "focusEndConfetti") as? Bool ?? true
  }

  static func forApplication() -> FocusNotifications {
    #if DEBUG
      if ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] != nil
        || NSClassFromString("XCTestCase") != nil
      {
        return FocusNotifications(
          defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard,
          authorize: { false }, deliver: { _ in })
      }
    #endif
    let center = UNUserNotificationCenter.current()
    let notifications = FocusNotifications(
      defaults: .standard,
      authorize: { try await center.requestAuthorization(options: [.alert, .sound]) },
      deliver: { try await center.add($0) })
    center.delegate = notifications
    return notifications
  }

  @discardableResult
  func requestPermission() async -> Bool {
    do {
      let granted = try await authorize()
      issue = granted ? nil : "请在「系统设置 → 通知 → Ytiv」中允许通知。"
      return granted
    } catch {
      issue = "无法请求通知权限，请稍后重试。"
      return false
    }
  }

  func shouldCelebrate(reduceMotion: Bool) -> Bool { confettiEnabled && !reduceMotion }

  func notify(ended: String, next: String?) async {
    guard enabled else { return }
    if let next {
      guard switches else { return }
      let body = ended == next ? "上一项已完成，继续「\(next)」。" : "「\(ended)」已结束，已进入「\(next)」。"
      await send(title: "专注切换", body: body)
    } else {
      await send(title: "专注结束", body: "「\(ended)」已完成，休息一下吧。")
    }
  }

  func sendTest() async {
    await send(title: "Ytiv 测试通知", body: "专注结束时，你会在这里收到提醒。")
  }

  private func send(title: String, body: String) async {
    guard await requestPermission() else { return }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    if sound { content.sound = .default }
    do {
      try await deliver(
        UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    } catch {
      issue = "发送通知失败，请检查系统通知设置后重试。"
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    notification.request.content.sound == nil ? [.banner, .list] : [.banner, .list, .sound]
  }
}
