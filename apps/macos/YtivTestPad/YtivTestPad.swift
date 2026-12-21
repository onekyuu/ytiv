import SwiftUI

// UI-test fixture. The text exists only for the lifetime of this process.
@main
struct YtivTestPad: App {
  @State private var draft = ""

  var body: some Scene {
    Window("Ytiv Test Pad", id: "scratch") {
      TextField("未保存的测试文稿", text: $draft)
        .accessibilityIdentifier("scratchText")
        .padding().frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        .task {
          let env = ProcessInfo.processInfo.environment
          guard let index = env["YTIV_PAD_SCREEN"].flatMap(Int.init),
            NSScreen.screens.indices.contains(index)
          else { return }
          await Task.yield()
          guard let window = NSApp.windows.first(where: { $0.title == "Ytiv Test Pad" }) else { return }
          window.setFrame(NSScreen.screens[index].visibleFrame, display: true)
          if env["YTIV_PAD_FULLSCREEN"] == "1" { window.toggleFullScreen(nil) }
        }
    }
    .defaultSize(width: 360, height: 90)
  }
}
