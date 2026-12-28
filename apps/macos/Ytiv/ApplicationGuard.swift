import AppKit
import Combine
import FocusCore

struct ForegroundApp {
  let id: String
  let processID: pid_t
  let isHidden: Bool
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
    guard let app = NSWorkspace.shared.frontmostApplication, app.isActive else { return nil }
    return from(app)
  }

  @MainActor
  static func visible() -> [Self] {
    let owners = Set(AppWindow.onScreen().map(\.owner))
    return NSWorkspace.shared.runningApplications.compactMap { app in
      guard owners.contains(app.processIdentifier) else { return nil }
      return from(app)
    }
  }

  @MainActor
  private static func from(_ app: NSRunningApplication) -> Self? {
    guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      let id = app.bundleIdentifier, !id.isEmpty
    else { return nil }
    #if DEBUG
      // Synthetic schedules must never act on other apps on the developer's desktop.
      if ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] != nil
        || NSClassFromString("XCTestCase") != nil,
        id != "local.ytiv.testpad"
      {
        return nil
      }
    #endif
    return Self(
      id: id, processID: app.processIdentifier, isHidden: app.isHidden,
      name: app.localizedName ?? id, policy: app.activationPolicy,
      bundleURL: app.bundleURL,
      hide: {
        #if DEBUG
          let env = ProcessInfo.processInfo.environment
          if id == "local.ytiv.testpad", env["YTIV_UI_TEST_DIRECTORY"] != nil,
            env["YTIV_UI_TEST_REFUSE_HIDE"] == "1"
          {
            return false
          }
        #endif
        return app.hide()
      },
      restore: {
        guard NSApp.isActive, !app.isTerminated else { return }
        if app.isHidden { app.unhide() }
        NSApp.yieldActivation(to: app)
        if !app.activate(from: .current, options: []) {
          app.activate(options: [])
        }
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
    var needsManualSwitch = false
    let occurrenceID: String
    let profileID: UUID
  }

  private(set) var interruption: Interruption?
  var showStatus: (() -> Void)?
  private let monitor: FocusMonitor
  private let frontmost: () -> ForegroundApp?
  private let visibleApps: () -> [ForegroundApp]
  private let waitForSwitch: @MainActor () async throws -> Void
  @ObservationIgnored private var verification: Task<Void, Never>?
  @ObservationIgnored private var covers: [pid_t: WindowCover] = [:]
  private var activations: AnyCancellable?
  private var lastPolicy: Policy?

  init(
    monitor: FocusMonitor, frontmost: @escaping () -> ForegroundApp?,
    visibleApps: @escaping () -> [ForegroundApp] = { [] },
    waitForSwitch: @escaping @MainActor () async throws -> Void = {
      try await Task.sleep(for: .milliseconds(300))
    }
  ) {
    self.monitor = monitor
    self.frontmost = frontmost
    self.visibleApps = visibleApps
    self.waitForSwitch = waitForSwitch
  }

  func start() {
    guard activations == nil else { return }
    let center = NSWorkspace.shared.notificationCenter
    activations = center.publisher(for: NSWorkspace.didActivateApplicationNotification)
      .merge(
        with: center.publisher(for: NSWorkspace.didHideApplicationNotification),
        center.publisher(for: NSWorkspace.didDeactivateApplicationNotification)
      )
      .sink { [weak self] notification in
        let activated = notification.name == NSWorkspace.didActivateApplicationNotification
        Task { @MainActor in
          guard let self else { return }
          if activated {
            self.checkApplications()
          } else if self.interruption?.needsManualSwitch == true {
            // A late hide or deactivation can resolve a warning without another activation.
            self.updateWarning()
          }
        }
      }
    observeRestrictions()
  }

  func stop() {
    activations = nil
    lastPolicy = nil
    for cover in covers.values { cover.stop() }
    covers.removeAll()
    dismiss()
  }

  func dismiss() {
    verification?.cancel()
    verification = nil
    interruption = nil
  }

  private struct Policy: Equatable {
    let occurrence: String?
    let profile: UUID?
    let chromeDisconnected: Bool
    let edgeDisconnected: Bool
    let permittedApps: Set<String>
  }

  private func observeRestrictions() {
    guard activations != nil else { return }
    let policy = withObservationTracking {
      Policy(
        occurrence: monitor.current?.event.id, profile: monitor.current?.profile.id,
        chromeDisconnected: monitor.chromeDisconnected, edgeDisconnected: monitor.edge.restricted,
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
    checkApplications(includeBackground: true)
  }

  private func isRestricted(_ app: ForegroundApp) -> Bool {
    app.canRestrict && !monitor.isAllowed(.application(app.id))
  }

  private func restrictedForeground() -> ForegroundApp? {
    guard let app = frontmost(), isRestricted(app) else { return nil }
    return app
  }

  private func updateWarning() {
    guard let notice = interruption else { return }
    let current = restrictedForeground()
    // During reactivation the hidden flag can lag. Only use it to assess the outcome.
    interruption?.needsManualSwitch =
      current?.processID == notice.app.processID && current?.id == notice.id
      && current?.isHidden == false
  }

  private func checkApplications(includeBackground: Bool = false) {
    guard activations != nil else { return }
    for (pid, cover) in covers where monitor.isAllowed(.application(cover.appID)) {
      cover.stop()
      covers[pid] = nil
    }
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
    verification?.cancel()
    let foreground = restrictedForeground()
    if includeBackground {
      // Starting manual focus puts Ytiv in front of other still-visible windows.
      for app in visibleApps() where app.processID != foreground?.processID && isRestricted(app) {
        hide(app)
      }
    }
    guard let app = foreground else {
      if interruption?.needsManualSwitch == true { interruption?.needsManualSwitch = false }
      return
    }
    hide(app)
    interruption = Interruption(
      app: app, occurrenceID: session.event.id, profileID: session.profile.id)
    let generation = monitor.sessionGeneration
    verification = Task { [weak self, waitForSwitch] in
      do { try await waitForSwitch() } catch { return }
      guard let self, !Task.isCancelled, self.monitor.sessionGeneration == generation
      else { return }
      self.updateWarning()
    }
    showStatus?()
  }

  private func hide(_ app: ForegroundApp) {
    // hide() only reports whether the request was sent.
    _ = app.hide()
    if covers[app.processID] == nil, let cover = WindowCover(app: app) {
      covers[app.processID] = cover
      cover.start { [weak self] in self?.covers[app.processID] = nil }
    }
  }
}
