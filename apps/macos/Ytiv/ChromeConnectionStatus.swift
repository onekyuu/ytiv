import SwiftUI

struct ChromeConnectionStatus: View {
  let monitor: FocusMonitor
  let bridgeReady: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label("Chrome 扩展", systemImage: "globe")
        Spacer()
        if !bridgeReady {
          badge("本机通信不可用", color: .red)
        } else {
          switch monitor.chromeConnection {
          case .waiting: badge("未连接", color: .secondary)
          case .connected: badge("已连接", color: .green)
          case .lost: badge("已断开", color: .orange)
          }
        }
      }
      if !bridgeReady {
        Text("请退出重复运行的 Ytiv，再重新启动。")
      } else {
        if let date = monitor.lastChromeSyncDate {
          Text("最近同步 · \(date.formatted(date: .abbreviated, time: .standard))")
            .monospacedDigit().accessibilityIdentifier("chromeLastSync")
        }
        switch monitor.chromeConnection {
        case .waiting:
          Text("尚未收到同步。请打开 Chrome，确认 Ytiv 扩展已加载并启用。")
        case .connected(let incognito):
          Text(incognito ? "最近同步的配置已授权无痕窗口。" : "最近同步的配置未授权无痕窗口，普通窗口已连接。")
        case .lost:
          Text("超过 10 秒未收到同步。请打开 Chrome，检查扩展是否启用，必要时重新加载。")
        }
      }
    }
    .font(.callout).foregroundStyle(.secondary)
  }

  private func badge(_ title: String, color: Color) -> some View {
    HStack(spacing: 6) {
      Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
      Text(title).accessibilityIdentifier("chromeConnection")
    }
    .fontWeight(.semibold).foregroundStyle(.primary)
  }
}
