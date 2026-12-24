import AppKit
import WebKit

@MainActor
final class FocusCelebration: NSObject, WKScriptMessageHandler {
  private var panel: NSPanel?
  private var timeout: Task<Void, Never>?

  func play() {
    let mouse = NSEvent.mouseLocation
    guard panel == nil,
      let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main,
      let page = Bundle.main.url(
        forResource: "realistic", withExtension: "html", subdirectory: "Confetti")
    else { return }

    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    let view = WKWebView(
      frame: NSRect(origin: .zero, size: screen.frame.size), configuration: configuration)
    // WebKit on macOS paints an opaque page even with a clear under-page color.
    guard view.responds(to: NSSelectorFromString("_setDrawsBackground:")) else { return }
    view.setValue(false, forKey: "drawsBackground")
    view.underPageBackgroundColor = .clear
    view.configuration.userContentController.add(self, name: "finished")

    let panel = NSPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
    panel.contentView = view
    self.panel = panel
    view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    panel.orderFrontRegardless()

    // Also release the overlay if WebKit never delivers the completion message.
    timeout = Task {
      do { try await Task.sleep(for: .seconds(8)) } catch { return }
      stop()
    }
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    if message.webView === panel?.contentView { stop() }
  }

  func stop() {
    timeout?.cancel()
    timeout = nil
    if let view = panel?.contentView as? WKWebView {
      view.configuration.userContentController.removeScriptMessageHandler(forName: "finished")
      view.stopLoading()
    }
    panel?.orderOut(nil)
    panel = nil
  }
}
