import AppKit

/// Covers only a restricted process's still-visible maximized or full-screen windows.
@MainActor
final class WindowCover {
  let appID: String
  private let process: NSRunningApplication
  private var panels: [Int: NSPanel] = [:]
  private var check: Task<Void, Never>?

  init?(app: ForegroundApp) {
    guard NSScreen.screens.count > 1,
      let process = NSRunningApplication(processIdentifier: app.processID),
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
    let screens = NSScreen.screens
    guard !process.isTerminated, screens.count > 1,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else {
      stop()
      return
    }
    var remaining = Set(panels.keys)
    var above = Set<Int>()
    for entry in windows {
      guard let owner = entry[kCGWindowOwnerPID as String] as? pid_t,
        let number = entry[kCGWindowNumber as String] as? Int,
        entry[kCGWindowLayer as String] as? Int == 0
      else { continue }
      // Quartz lists front to back. Reactivation can bring the document above its panel.
      if owner == ProcessInfo.processInfo.processIdentifier { above.insert(number) }
      guard owner == process.processIdentifier,
        let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
        var frame = CGRect(dictionaryRepresentation: bounds)
      else { continue }
      // Quartz measures down from the primary display's top edge, AppKit measures up.
      frame.origin.y = screens[0].frame.maxY - frame.maxY
      guard let screen = screens.first(where: {
        frame.contains($0.visibleFrame.insetBy(dx: 2, dy: 2))
      }) else { continue }
      remaining.remove(number)
      let rect = frame.intersection(screen.frame)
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
