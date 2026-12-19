import ServiceManagement
import SwiftUI

struct ScheduleSettings: View {
  private static let presets = [1, 3, 5, 10]
  let library: ProfileLibrary
  let monitor: FocusMonitor
  let bridgeReady: Bool
  let setup: ChromeSetup?
  @State private var showSetup = false
  @AppStorage(CalendarAccess.preferenceKey) private var enabled = false
  @State private var login = LoginItem()
  @State private var requestFailed = false
  @State private var requesting = false
  @State private var lastHandshake = HandshakeServer.lastHandshake
  @Environment(\.dismiss) private var dismiss
  @State private var duration: Int
  @State private var customMinutes: String

  init(library: ProfileLibrary, monitor: FocusMonitor, bridgeReady: Bool, setup: ChromeSetup?) {
    self.setup = setup
    self.library = library
    self.monitor = monitor
    self.bridgeReady = bridgeReady
    let minutes = library.accessMinutes
    _duration = State(initialValue: Self.presets.contains(minutes) ? minutes : 0)
    _customMinutes = State(initialValue: String(minutes))
  }

  private var minutes: Int { duration == 0 ? Int(customMinutes) ?? 0 : duration }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("设置与连接").font(.title3.bold())
        Spacer()
        Button("完成") {
          guard minutes == library.accessMinutes || library.setAccessMinutes(minutes) else {
            return
          }
          monitor.synchronizeCalendarAccess()
          dismiss()
        }
        .disabled(minutes <= 0 || requesting)
        .accessibilityIdentifier("doneSettings")
      }.padding()
      Divider()
      Form {
        Section {
          Toggle("按 Apple 日历自动专注", isOn: $enabled)
            .accessibilityIdentifier("calendarScheduling")
          Text(permissionMessage).accessibilityIdentifier("calendarPermission")
          if enabled && monitor.access == .needsAuthorization {
            Button("请求日历权限") { requesting = true }.disabled(requesting)
          }
          if monitor.access == .denied {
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
        Section {
          Picker("临时放行时长", selection: $duration) {
            ForEach(Self.presets, id: \.self) { Text("\($0) 分钟").tag($0) }
            Text("自定义").tag(0)
          }.pickerStyle(.menu).accessibilityIdentifier("accessDuration")
          if duration == 0 {
            TextField("分钟数", text: $customMinutes).accessibilityIdentifier("customMinutes")
            if minutes <= 0 { Text("请输入正整数分钟数。").foregroundStyle(.red) }
          }
          if let message = library.errorMessage { Text(message).foregroundStyle(.red) }
        } footer: {
          Text("点「完成」保存时长，对所有模式的下次放行生效。")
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
          if let setup {
            Button("安装与修复 Chrome 扩展…") { showSetup = true }
              .accessibilityIdentifier("chromeSetup")
              .sheet(isPresented: $showSetup) { SetupGuide(setup: setup, monitor: monitor) }
          }
          Text(bridgeReady ? "本机通信已就绪" : "本机通信不可用，请检查是否重复启动。")
            .accessibilityIdentifier("chromeConnection")
          if let allowed = monitor.chromeIncognitoAllowed {
            Text(allowed ? "最近同步的配置已授权无痕窗口。" : "最近同步的配置未授权无痕窗口。")
          } else if bridgeReady {
            Text("尚未同步或连接已中断，请确认扩展已启用。")
          }
          Text("每个 Chrome 配置文件都需单独安装并启用扩展。如需保护无痕窗口，在扩展详情中开启「在无痕模式下启用」。")
            .foregroundStyle(.secondary).accessibilityIdentifier("chromeCoverage")
          if monitor.chromeDisconnected {
            Text("扩展未同步。可临时放行 Chrome，打开 chrome://extensions，启用或重新加载 Ytiv。检查本机宿主注册路径，连接恢复后自动解除此限制。")
          }
          if let lastHandshake {
            LabeledContent(
              "最近一次握手", value: lastHandshake.formatted(date: .abbreviated, time: .standard))
          }
        }
        DisclosureGroup("单个日历只读检查") { CalendarCheck() }
      }.formStyle(.grouped)
    }
    .frame(width: 520, height: 590)
    .onReceive(HandshakeServer.handshakeUpdates.receive(on: RunLoop.main)) { lastHandshake = $0 }
    .onAppear { monitor.synchronizeCalendarAccess() }
    .onChange(of: enabled) {
      requestFailed = false
      monitor.synchronizeCalendarAccess()
      requesting = enabled && monitor.access == .needsAuthorization
    }
    .task(id: requesting) {
      guard requesting else { return }
      do {
        let granted = try await monitor.requestCalendarAccess()
        requestFailed = !granted
      } catch {
        if !Task.isCancelled { requestFailed = true }
      }
      requesting = false
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      login.refresh()
      monitor.synchronizeCalendarAccess()
    }
  }

  private var permissionMessage: String {
    if requestFailed && monitor.access == .needsAuthorization { return "日历授权请求失败，请重试。" }
    switch monitor.access {
    case .granted: return "日历权限已授予"
    case .denied: return "日历权限被拒绝或受限，请在系统设置中重新授权。"
    case .disabled: return "日历联动已关闭。"
    case .needsAuthorization: return "需要日历完全访问权限，请点击下方按钮授权。"
    }
  }
}
