import SwiftUI

// UI-test fixture. The text exists only for the lifetime of this process.
@main
struct YtivTestPad: App {
  @State private var draft = ""

  var body: some Scene {
    Window("Ytiv Test Pad", id: "scratch") {
      TextField("未保存的测试文稿", text: $draft)
        .accessibilityIdentifier("scratchText")
        .padding().frame(width: 360)
    }
  }
}
