import AppKit
import FocusCore
import SwiftUI

@MainActor
final class AppRuntime: NSObject, NSApplicationDelegate {
  let notifications = FocusNotifications.forApplication()
  let calendarSources: CalendarSources
  let library: ProfileLibrary
  let monitor: FocusMonitor
  let calendarInput: CalendarInput
  let applicationGuard: ApplicationGuard
  let setup: ChromeSetup?
  let server: HandshakeServer?
  private var statusItem: NSStatusItem?
  private var startup: Task<Void, Never>?
  var openMain: (() -> Void)?

  override init() {
    let environment = ProcessInfo.processInfo.environment
    var directory = URL.applicationSupportDirectory.appending(path: "Ytiv")
    #if DEBUG
      if let path = environment["YTIV_UI_TEST_DIRECTORY"] {
        directory = URL(fileURLWithPath: path)
      } else if NSClassFromString("XCTestCase") != nil {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(
          "YtivTests-" + UUID().uuidString)
      }
    #endif
    calendarSources = CalendarSources(directory: directory)
    calendarInput = CalendarInput(
      sources: calendarSources, cloud: CloudCalendarFeed(sources: calendarSources))
    let library = ProfileLibrary(url: directory.appendingPathComponent("settings.json"))
    self.library = library
    #if DEBUG
      if environment["YTIV_UI_TEST_INSTALLATION"] == "1",
        environment["YTIV_UI_TEST_DIRECTORY"] != nil
      {
        setup = ChromeSetup(app: Bundle.main.bundleURL, support: directory, canInstall: true)
      } else {
        setup = nil
      }
    #else
      let app = Bundle.main.bundleURL
      let locations = FileManager.default.urls(
        for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
      let installed = locations.contains { app.path.hasPrefix($0.path + "/") }
      setup = ChromeSetup(app: app, support: .applicationSupportDirectory, canInstall: installed)
    #endif
    monitor = Self.makeMonitor(
      library: library, environment: environment, input: calendarInput)
    setup?.attach(monitor.chrome)
    setup?.edgeSetup?.attach(monitor.edge)
    monitor.onFocusEnd = { [notifications] ended, next in
      Task { await notifications.notify(ended: ended, next: next) }
    }
    monitor.onCelebrate = { [notifications] in
      let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      if notifications.shouldCelebrate(reduceMotion: reduceMotion) {
        notifications.celebration.play()
      }
    }
    monitor.calendarSource = { [calendarSources] in calendarSources.activeSource }
    calendarSources.selectionChanged = { [weak monitor, weak calendarInput] in
      calendarInput?.reset()
      monitor?.sourceChanged()
    }
    server = HandshakeServer(monitor: monitor)
    applicationGuard = ApplicationGuard(
      monitor: monitor, frontmost: ForegroundApp.current, visibleApps: ForegroundApp.visible)
    super.init()
    library.selection = nil
  }

  func loadCalendarNames() async throws -> [String] {
    #if DEBUG
      let environment = ProcessInfo.processInfo.environment
      if environment["YTIV_UI_TEST_DIRECTORY"] != nil {
        guard let names = environment["YTIV_UI_TEST_CALENDARS"] else {
          throw CocoaError(.fileReadNoPermission)
        }
        return try JSONDecoder().decode([String].self, from: Data(names.utf8))
      }
    #endif
    return try await calendarInput.names()
  }

  private static func makeMonitor(
    library: ProfileLibrary, environment: [String: String], input: CalendarInput
  )
    -> FocusMonitor
  {
    let profiles = { library.profiles }
    let accessMinutes = { library.accessMinutes }
    #if DEBUG
      if environment["YTIV_UI_TEST_DIRECTORY"] != nil || NSClassFromString("XCTestCase") != nil {
        if environment["YTIV_UI_TEST_PERMISSION"] == "1",
          let path = environment["YTIV_UI_TEST_DIRECTORY"]
        {
          let file = URL(fileURLWithPath: path).appendingPathComponent("permission")
          return FocusMonitor(
            profiles: profiles, now: Date.init,
            access: {
              guard let value = try? String(contentsOf: file, encoding: .utf8) else {
                return .needsAuthorization
              }
              return value == "granted" ? .granted : .denied
            },
            requestAccess: {
              try Data("granted".utf8).write(to: file, options: .atomic)
              return true
            }, read: { _ in [] })
        }
        if environment["YTIV_UI_TEST_PAIR"] == "1",
          let path = environment["YTIV_UI_TEST_DIRECTORY"],
          let calendar = library.profiles.first?.calendars.first,
          let replay = CalendarReplay(directory: URL(fileURLWithPath: path), calendar: calendar)
        {
          return FocusMonitor(
            profiles: profiles, now: replay.now, accessMinutes: accessMinutes,
            read: { _ in replay.events })
        }
        guard let title = environment["YTIV_UI_TEST_EVENT"] else {
          return FocusMonitor(
            profiles: profiles, now: Date.init, access: { .disabled }, read: { _ in [] })
        }
        let start = Date().addingTimeInterval(6)
        let event = FocusEvent(
          id: "fixture", title: title, notes: "", calendarName: "练习",
          start: start, end: start.addingTimeInterval(180), isAllDay: false, isCancelled: false)
        if environment["YTIV_UI_TEST_FAST_HOLD"] == "1" {
          return FocusMonitor(
            profiles: profiles, now: Date.init,
            uptime: { ProcessInfo.processInfo.systemUptime * 20 },
            accessMinutes: accessMinutes, read: { _ in [event] })
        }
        return FocusMonitor(
          profiles: profiles, now: Date.init, accessMinutes: accessMinutes, read: { _ in [event] })
      }
    #endif
    return FocusMonitor(
      profiles: profiles, now: Date.init,
      access: { input.access }, requestAccess: { try await input.apple.requestFullAccess() },
      accessMinutes: accessMinutes, read: input.events)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem = item
    item.button?.setAccessibilityIdentifier("ytivStatus")
    item.button?.target = self
    item.button?.action = #selector(showStatus)
    updateStatusItem()
    applicationGuard.showStatus = { [weak self] in self?.showStatus() }
    server?.session.showUnlock = { [weak self] host in
      self?.monitor.requestedWebsite = host
      self?.showStatus()
    }
    applicationGuard.start()
    startup = Task {
      await monitor.start()
      if !calendarSources.pendingCleanup.isEmpty {
        // Failed deletions remain queued for the retry action in Settings.
        try? await calendarSources.retryCleanup()
      }
      if !Task.isCancelled, calendarSources.enabled, notifications.enabled {
        await notifications.requestPermission()
      }
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationWillTerminate(_ notification: Notification) {
    startup?.cancel()
    notifications.celebration.stop()
    applicationGuard.stop()
    monitor.stop()
    if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
  }

  @objc private func showStatus() {
    library.selection = nil
    openMain?()
    NSApp.activate(ignoringOtherApps: true)
  }

  private func updateStatusItem() {
    guard let item = statusItem, let button = item.button else { return }
    let countdown = withObservationTracking {
      monitor.current == nil ? nil : monitor.countdown
    } onChange: { [weak self] in
      Task { @MainActor in self?.updateStatusItem() }
    }
    if let countdown {
      let size = NSFont.menuBarFont(ofSize: 0).pointSize
      button.font = .monospacedDigitSystemFont(ofSize: size, weight: .regular)
      button.title = "◷ " + countdown
      // Keep the space reserved for long sessions even after 100:00 becomes 99:59.
      item.length = max(item.length, ceil(button.intrinsicContentSize.width))
    } else {
      item.length = NSStatusItem.variableLength
      button.font = .menuBarFont(ofSize: 0)
      button.title = "Ytiv"
    }
    button.setAccessibilityLabel(countdown.map { "Ytiv 专注剩余 " + $0 } ?? "Ytiv")
    button.toolTip = "显示当前专注状态"
  }
}

#if DEBUG
  // Replay only anonymous intervals. The original calendar and system clock stay untouched.
  private struct CalendarReplay {
    private static let stepSeconds: TimeInterval = 12
    private let started = ContinuousClock.now
    private let boundaries: [Date]
    let events: [FocusEvent]

    init?(directory: URL, calendar: String) {
      let url = directory.appendingPathComponent("intervals.json")
      guard let data = try? Data(contentsOf: url),
        let lengths = try? JSONDecoder().decode([TimeInterval].self, from: data),
        lengths.count == 3, lengths.allSatisfy({ $0 > 0 && $0.isFinite })
      else { return nil }
      // Anchor in the future so Chrome's own wall clock cannot expire a replay early.
      let start = Date().addingTimeInterval(60)
      let pause = start.addingTimeInterval(lengths[0])
      let resume = pause.addingTimeInterval(lengths[1])
      let end = resume.addingTimeInterval(lengths[2])
      boundaries = [start.addingTimeInterval(-Self.stepSeconds), start, pause, resume, end]
      events = [(start, pause), (resume, end)].enumerated().map { index, interval in
        FocusEvent(
          id: "pair-\(index)", title: "专注 \(index + 1)", notes: "", calendarName: calendar,
          start: interval.0, end: interval.1, isAllDay: false, isCancelled: false)
      }
    }

    func now() -> Date {
      // Give the test apps and the browser twelve real seconds to observe each interval.
      let elapsed = started.duration(to: .now).components
      let position =
        (Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) / Self.stepSeconds
      let index = Int(position)
      guard index < boundaries.count - 1 else { return boundaries[boundaries.count - 1] }
      let length = boundaries[index + 1].timeIntervalSince(boundaries[index])
      return boundaries[index].addingTimeInterval(length * (position - Double(index)))
    }
  }
#endif
