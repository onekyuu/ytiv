import FocusCore
import SwiftUI

@main
struct YtivApp: App {
  @NSApplicationDelegateAdaptor(AppRuntime.self) private var runtime
  @Environment(\.openWindow) private var openWindow
  var body: some Scene {
    Window("Your time is valuable", id: "main") {
      ProfileWindow(
        library: runtime.library, monitor: runtime.monitor,
        applicationGuard: runtime.applicationGuard, setup: runtime.setup,
        bridgeReady: runtime.server != nil, loadCalendarNames: runtime.loadCalendarNames
      )
      .environment(runtime.calendarSources)
      .environment(runtime.calendarInput)
      .environment(runtime.notifications)
      .onAppear { runtime.openMain = { openWindow(id: "main") } }
    }
    .defaultSize(width: 840, height: 570)
  }
}

struct CalendarCheck: View {
  @State private var name = "test"
  @State private var checking = false
  @State private var result: CalendarProbe?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("日历连接", systemImage: "calendar")
        .font(.title2.bold())
      Text("仅读取指定日历未来 7 天的定时日程，不会修改日历。")
        .foregroundStyle(.secondary)
      HStack {
        TextField("测试日历名称", text: $name)
          .onChange(of: name) { result = nil }
          .disabled(checking)
        Button(checking ? "检查中…" : "授权并检查") {
          checking = true
          result = nil
          Task {
            result = await CalendarProbe.run(name: name)
            checking = false
          }
        }
        .disabled(checking || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .keyboardShortcut(.defaultAction)
      }
      Text(message).font(.callout).frame(minHeight: 36, alignment: .topLeading)
    }
  }

  private var message: String {
    switch result {
    case nil: return checking ? "正在检查日历…" : "请输入唯一的日历名称。"
    case .denied: return "请前往系统设置 → 隐私与安全性 → 日历，允许 Ytiv 完全访问。"
    case .unavailable: return "没有找到该日历，或有多个同名日历。"
    case .failed: return "无法请求日历权限，请检查系统设置后重试。"
    case .empty: return "已连接，未来 7 天没有可用的定时日程。"
    case .found: return "已连接，已找到定时日程。"
    }
  }
}
