import SwiftUI

struct ChromeConnectionStatus: View {
  let monitor: FocusMonitor
  let bridgeReady: Bool
  var edge = false
  private var link: FocusMonitor.BrowserLink { edge ? monitor.edge : monitor.chrome }
  private var browser: String { edge ? "Edge" : "Chrome" }
  private var privacy: String { edge ? "InPrivate" : "无痕" }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Label("\(browser) 扩展", systemImage: "globe")
        Spacer()
        if !link.enabled {
          badge("未启用", color: .secondary)
        } else if !bridgeReady {
          badge("本机通信不可用", color: .red)
        } else {
          switch link.state {
          case .waiting: badge("未连接", color: .secondary)
          case .connected: badge("已连接", color: .green)
          case .lost: badge("已断开", color: .orange)
          }
        }
      }
      if !link.enabled {
        Text("可在安装与修复中启用。")
      } else if !bridgeReady {
        Text("请退出重复运行的 Ytiv，再重新启动。")
      } else {
        if let date = link.date {
          Text("最近同步 · \(date.formatted(date: .abbreviated, time: .standard))")
            .monospacedDigit().accessibilityIdentifier(edge ? "edgeLastSync" : "chromeLastSync")
        }
        switch link.state {
        case .waiting:
          Text(link.probed ? "探测成功，等待规则同步。" : "尚未收到同步。请打开 \(browser)，确认 Ytiv 扩展已加载并启用。")
        case .connected(let incognito):
          Text(incognito ? "最近同步的配置已授权\(privacy)窗口。" : "最近同步的配置未授权\(privacy)窗口，普通窗口已连接。")
        case .lost:
          Text("超过 10 秒未收到同步。请打开 \(browser)，检查扩展是否启用，必要时重新加载。")
        }
      }
    }
    .font(.callout).foregroundStyle(.secondary)
  }

  private func badge(_ title: String, color: Color) -> some View {
    HStack(spacing: 6) {
      Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
      Text(title).accessibilityIdentifier(edge ? "edgeConnection" : "chromeConnection")
    }
    .fontWeight(.semibold).foregroundStyle(.primary)
  }
}
