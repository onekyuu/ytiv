import AppKit

struct AppWindow {
  let owner: pid_t
  let number: Int
  let frame: CGRect

  @MainActor
  static func onScreen() -> [Self] {
    guard let top = NSScreen.screens.first?.frame.maxY,
      let entries = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return entries.compactMap { entry in
      guard entry[kCGWindowLayer as String] as? Int == 0,
        (entry[kCGWindowAlpha as String] as? Double) != 0,
        let owner = entry[kCGWindowOwnerPID as String] as? pid_t,
        let number = entry[kCGWindowNumber as String] as? Int,
        let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
        var frame = CGRect(dictionaryRepresentation: bounds), !frame.isEmpty
      else { return nil }
      // Quartz measures down from the primary display's top edge, AppKit measures up.
      frame.origin.y = top - frame.maxY
      return Self(owner: owner, number: number, frame: frame)
    }
  }
}

/// Follows a restricted process's on-screen windows until hiding or release.
@MainActor
final class WindowCover {
  let appID: String
  private let process: NSRunningApplication
  private var panels: [Int: NSPanel] = [:]
  private var check: Task<Void, Never>?

  init?(app: ForegroundApp) {
    guard let process = NSRunningApplication(processIdentifier: app.processID),
      process.bundleIdentifier == app.id
    else { return nil }
    self.process = process
    appID = app.id
  }

  func start(finished: @escaping () -> Void) {
    check = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        guard let self, !Task.isCancelled else { return }
        self.refresh()
        if self.panels.isEmpty {
          finished()
          return
        }
      }
    }
  }

  func stop() {
    check?.cancel()
    for panel in panels.values { panel.orderOut(nil) }
    panels.removeAll()
  }

  private func refresh() {
    guard !process.isTerminated else {
      stop()
      return
    }
    var remaining = Set(panels.keys)
    var above = Set<Int>()
    for window in AppWindow.onScreen() {
      let number = window.number
      // Quartz lists front to back. Reactivation can bring the document above its panel.
      if window.owner == ProcessInfo.processInfo.processIdentifier { above.insert(number) }
      guard window.owner == process.processIdentifier else { continue }
      remaining.remove(number)
      let rect = window.frame
      if let panel = panels[number] {
        if panel.frame != rect { panel.setFrame(rect, display: true) }
        if !above.contains(panel.windowNumber) { panel.order(.above, relativeTo: number) }
        continue
      }
      let panel = NSPanel(
        contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      panel.collectionBehavior = [.canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
      panel.hidesOnDeactivate = false
      panel.hasShadow = false
      panel.backgroundColor = .windowBackgroundColor
      let label = NSTextField(labelWithString: "正在专注 · 此应用暂时受限")
      label.font = .preferredFont(forTextStyle: .title1)
      label.alignment = .center
      let height = label.intrinsicContentSize.height
      label.frame = NSRect(x: 0, y: (rect.height - height) / 2, width: rect.width, height: height)
      label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
      panel.contentView?.addSubview(label)
      // Keep other apps and system dialogs above the cover.
      panel.order(.above, relativeTo: number)
      panels[number] = panel
    }
    for number in remaining { panels.removeValue(forKey: number)?.orderOut(nil) }
  }
}
