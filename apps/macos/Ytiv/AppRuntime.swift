import AppKit
import FocusCore
import SwiftUI

@MainActor
final class AppRuntime: NSObject, NSApplicationDelegate {
  let library: ProfileLibrary
  let monitor: FocusMonitor
  let applicationGuard: ApplicationGuard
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
      }
    #endif
    let library = ProfileLibrary(url: directory.appendingPathComponent("settings.json"))
    self.library = library
    monitor = Self.makeMonitor(library: library, environment: environment)
    server = HandshakeServer(monitor: monitor)
    applicationGuard = ApplicationGuard(monitor: monitor, frontmost: ForegroundApp.current)
    super.init()
    library.selection = nil
  }

  private static func makeMonitor(library: ProfileLibrary, environment: [String: String])
    -> FocusMonitor
  {
    let profiles = { library.profiles }
    let accessMinutes = { library.accessMinutes }
    #if DEBUG
      if environment["YTIV_UI_TEST_DIRECTORY"] != nil || NSClassFromString("XCTestCase") != nil {
        guard let title = environment["YTIV_UI_TEST_EVENT"] else {
          return FocusMonitor(
            profiles: profiles, now: Date.init, access: { .disabled }, read: { _ in [] })
        }
        let start = Date().addingTimeInterval(6)
        let event = FocusEvent(
          id: "fixture", title: title, notes: "", calendarName: "练习",
          start: start, end: start.addingTimeInterval(180), isAllDay: false, isCancelled: false)
        return FocusMonitor(
          profiles: profiles, now: Date.init, accessMinutes: accessMinutes, read: { _ in [event] })
      }
    #endif
    let feed = CalendarFeed()
    return FocusMonitor(
      profiles: profiles, now: Date.init,
      access: {
        guard UserDefaults.standard.bool(forKey: CalendarAccess.preferenceKey) else {
          return .disabled
        }
        return .system
      }, accessMinutes: accessMinutes, read: { try await feed.events(at: $0) })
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
    startup = Task { await monitor.start() }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  func applicationWillTerminate(_ notification: Notification) {
    startup?.cancel()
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
    guard let button = statusItem?.button else { return }
    let title = withObservationTracking {
      monitor.current == nil ? "Ytiv" : "◷ " + monitor.countdown
    } onChange: { [weak self] in
      Task { @MainActor in self?.updateStatusItem() }
    }
    button.title = title
    button.setAccessibilityLabel(monitor.current == nil ? "Ytiv" : "Ytiv 专注剩余 " + monitor.countdown)
    button.toolTip = "显示当前专注状态"
  }
}
