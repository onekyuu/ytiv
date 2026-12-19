import EventKit
import ServiceManagement
import SwiftUI

struct ScheduleSettings: View {
  let monitor: FocusMonitor
  let bridgeReady: Bool
  @AppStorage(CalendarAccess.preferenceKey) private var enabled = false
  @State private var login = LoginItem()
  @State private var permission = CalendarAccess.system
  @State private var requestFailed = false
  @State private var requesting = false
  @State private var lastHandshake = HandshakeServer.lastHandshake
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("设置与连接").font(.title3.bold())
        Spacer()
        Button("完成") { dismiss() }
          .keyboardShortcut(.cancelAction).accessibilityIdentifier("doneSettings")
      }.padding()
      Divider()
      Form {
        Section {
          Toggle("按 Apple 日历自动专注", isOn: $enabled)
            .accessibilityIdentifier("calendarScheduling")
          Text(permissionMessage).accessibilityIdentifier("calendarPermission")
          if enabled && permission == .needsAuthorization {
            Button("请求日历权限") { requesting = true }.disabled(requesting)
          }
          if permission == .denied {
            Button("打开日历隐私设置") {
              if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
              {
                NSWorkspace.shared.open(url)
              }
            }
          }
        } footer: {
          Text("启用后只读查询所有已授权日历中的日程，在本机匹配日历名和标签。关闭后停止自动专注。")
        }
        Section("启动") {
          Toggle(
            "登录时启动 Ytiv",
            isOn: Binding(
              get: { login.status == .enabled || login.status == .requiresApproval },
              set: login.setEnabled)
          )
          .accessibilityIdentifier("launchAtLogin")
          if login.status == .requiresApproval {
            Button("需要批准，打开系统登录项设置") { SMAppService.openSystemSettingsLoginItems() }
          }
          if let message = login.errorMessage { Text(message).foregroundStyle(.red) }
        }
        Section("Chrome 扩展") {
          Text(bridgeReady ? "本机通信已就绪" : "本机通信不可用，请检查是否重复启动。")
            .accessibilityIdentifier("chromeConnection")
          if let lastHandshake {
            LabeledContent(
              "最近一次握手", value: lastHandshake.formatted(date: .abbreviated, time: .standard))
          } else if bridgeReady {
            Text("本次启动尚未收到握手。请从 Chrome 扩展发起连接检查。")
              .foregroundStyle(.secondary)
          }
        }
        DisclosureGroup("单个日历只读检查") { CalendarCheck() }
      }.formStyle(.grouped)
    }
    .frame(width: 520, height: 510)
    .onReceive(HandshakeServer.handshakeUpdates.receive(on: RunLoop.main)) { lastHandshake = $0 }
    .onChange(of: enabled) {
      requestFailed = false
      requesting = enabled && CalendarAccess.system == .needsAuthorization
      monitor.requestRefresh()
    }
    .task(id: requesting) {
      guard requesting else { return }
      do {
        _ = try await EKEventStore().requestFullAccessToEvents()
      } catch {
        if !Task.isCancelled { requestFailed = true }
      }
      requesting = false
      permission = .system
      monitor.requestRefresh()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      permission = .system
      login.refresh()
      monitor.requestRefresh()
    }
  }

  private var permissionMessage: String {
    if requestFailed { return "日历授权请求失败，请重试。" }
    switch permission {
    case .granted: return "日历权限已授予"
    case .denied: return "日历权限被拒绝或受限，请在系统设置中重新授权。"
    case .disabled, .needsAuthorization: return "需要日历完全访问权限，开启联动时申请。"
    }
  }
}
