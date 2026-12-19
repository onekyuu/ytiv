import AppKit
import Combine
import FocusCore

struct ForegroundApp {
  let id: String
  let name: String
  let policy: NSApplication.ActivationPolicy
  let bundleURL: URL?
  let hide: () -> Bool
  let restore: () -> Void

  private static let systemServices: Set<String> = [
    "com.apple.loginwindow", "com.apple.SecurityAgent", "com.apple.authorizationhost",
    "com.apple.CoreAuthUI", "com.apple.tcc.AuthorizationPromptService", "com.apple.NetAuthAgent",
    "com.apple.coreservices.uiagent", "com.apple.systempreferences", "com.apple.controlcenter",
    "com.apple.UserNotificationCenter", "com.apple.TextInputSwitcher",
    "com.apple.TextInputMenuAgent",
  ]

  var canRestrict: Bool {
    guard policy == .regular, id != Bundle.main.bundleIdentifier,
      !Self.systemServices.contains(id)
    else { return false }
    // Input methods can have their own foreground configuration or candidate windows.
    return bundleURL?.pathComponents.contains("Input Methods") != true
  }

  @MainActor
  static func current() -> Self? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.isActive,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      let id = app.bundleIdentifier, !id.isEmpty
    else { return nil }
    #if DEBUG
      // Synthetic schedules must never act on other apps on the developer's desktop.
      if ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] != nil,
        id != "local.ytiv.testpad"
      {
        return nil
      }
    #endif
    return Self(
      id: id, name: app.localizedName ?? id, policy: app.activationPolicy,
      bundleURL: app.bundleURL, hide: { app.hide() },
      restore: {
        guard NSApp.isActive, !app.isTerminated else { return }
        app.unhide()
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: [])
      })
  }
}

@MainActor
@Observable
final class ApplicationGuard {
  struct Interruption {
    let app: ForegroundApp
    var id: String { app.id }
    var name: String { app.name }
    let hideRequested: Bool
    let occurrenceID: String
    let profileID: UUID
  }

  private(set) var interruption: Interruption?
  var showStatus: (() -> Void)?
  private let monitor: FocusMonitor
  private let frontmost: () -> ForegroundApp?
  private var activations: AnyCancellable?
  private var lastPolicy: Policy?

  init(monitor: FocusMonitor, frontmost: @escaping () -> ForegroundApp?) {
    self.monitor = monitor
    self.frontmost = frontmost
  }

  func start() {
    guard activations == nil else { return }
    activations = NSWorkspace.shared.notificationCenter
      .publisher(for: NSWorkspace.didActivateApplicationNotification)
      .sink { [weak self] _ in
        // Read the actual foreground after activation, not a possibly stale notification payload.
        Task { @MainActor in self?.checkForeground() }
      }
    observeRestrictions()
  }

  func stop() {
    activations = nil
    lastPolicy = nil
    dismiss()
  }

  func dismiss() {
    interruption = nil
  }

  private struct Policy: Equatable {
    let occurrence: String?
    let profile: UUID?
    let chromeDisconnected: Bool
    let permittedApps: Set<String>
  }

  private func observeRestrictions() {
    guard activations != nil else { return }
    let policy = withObservationTracking {
      Policy(
        occurrence: monitor.current?.event.id, profile: monitor.current?.profile.id,
        chromeDisconnected: monitor.chromeDisconnected,
        permittedApps: Set(
          monitor.grants.keys.compactMap { target -> String? in
            guard case .application(let id) = target else { return nil }
            return id
          }))
    } onChange: { [weak self] in
      Task { @MainActor in self?.observeRestrictions() }
    }
    // A routine calendar rescan or countdown tick must not steal focus again.
    guard policy != lastPolicy else { return }
    lastPolicy = policy
    checkForeground()
  }

  private func checkForeground() {
    guard activations != nil else { return }
    guard let session = monitor.current else {
      dismiss()
      return
    }
    if let interruption {
      if interruption.occurrenceID != session.event.id
        || interruption.profileID != session.profile.id
      {
        dismiss()
      } else if monitor.isAllowed(.application(interruption.id)) {
        dismiss()
        if monitor.grantSeconds(.application(interruption.id)) > 0 {
          interruption.app.restore()
        }
      }
    }
    guard let app = frontmost(), app.canRestrict,
      !monitor.isAllowed(.application(app.id))
    else { return }
    interruption = Interruption(
      app: app, hideRequested: app.hide(),
      occurrenceID: session.event.id, profileID: session.profile.id)
    showStatus?()
  }
}
