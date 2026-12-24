import ServiceManagement
import SwiftUI

struct ScheduleSettings: View {
  private static let presets = [1, 3, 5, 10]
  let library: ProfileLibrary
  let monitor: FocusMonitor
  let bridgeReady: Bool
  let setup: ChromeSetup?
  @State private var showSetup = false
  @Environment(FocusNotifications.self) private var notifications
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(CalendarSources.self) private var sources
  @Environment(CalendarInput.self) private var input
  @State private var showSources = false
  private var enabled: Bool { sources.enabled }
  @State private var login = LoginItem()
  @State private var cleanupFailed = false
  @State private var requestFailed = false
  @State private var requesting = false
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
    @Bindable var reminders = notifications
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
          Button("选择日历来源…") { showSources = true }
            .accessibilityIdentifier("chooseCalendarSource")
            .disabled(sources.loadFailed || requesting)
            .sheet(isPresented: $showSources) { CalendarSourceSetup(input: input) }
          Toggle(
            "按 \(sources.selectedSource?.name ?? "日历") 自动专注",
            isOn: Binding(get: { enabled }, set: sources.setEnabled)
          )
          .accessibilityIdentifier("calendarScheduling")
          .disabled(sources.loadFailed || sources.selectedSource == nil)
          if let error = sources.errorMessage { Text(error).foregroundStyle(.red) }
          if !sources.pendingCleanup.isEmpty {
            Button("重试清理已断开的日历凭据") {
              Task {
                do { try await sources.retryCleanup() } catch { cleanupFailed = true }
              }
            }
            if cleanupFailed { Text("凭据清理失败，请检查钥匙串后重试。").foregroundStyle(.red) }
          }
          Text(permissionMessage).accessibilityIdentifier("calendarPermission")
          if let notice = sources.renameNotice {
            Text(notice).foregroundStyle(.orange).accessibilityIdentifier("calendarRename")
            Button("知道了") { sources.dismissRenameNotice() }
          }
          if enabled && sources.selectedSource != .apple {
            cloudStatus
          }
          if enabled && sources.selectedSource == .apple && monitor.access == .needsAuthorization {
            Button("请求日历权限") { requesting = true }.disabled(requesting)
          }
          if sources.selectedSource == .apple && monitor.access == .denied {
            Button("打开日历隐私设置") {
              if let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
              {
                NSWorkspace.shared.open(url)
              }
            }
          }
        } footer: {
          Text("只读取当前来源的日程，在本机匹配日历名和标签。切换来源会保留原授权。")
        }
        Section {
          ChromeConnectionStatus(monitor: monitor, bridgeReady: bridgeReady)
          ChromeConnectionStatus(monitor: monitor, bridgeReady: bridgeReady, edge: true)
          if let setup {
            Button("安装与修复浏览器扩展…") { showSetup = true }
              .accessibilityIdentifier("chromeSetup")
              .sheet(isPresented: $showSetup) {
                SetupGuide(setup: setup, monitor: monitor, bridgeReady: bridgeReady)
              }
          }
          if monitor.edge.restricted { Text("Edge 暂时受限，请修复扩展连接或临时放行 Edge。") }
          if monitor.chromeDisconnected {
            Text("网站保护已暂停，Chrome 暂时受限。可临时放行 Chrome 后检查扩展。")
          }
        } footer: {
          Text("每个浏览器配置文件需单独启用扩展。请在扩展详情中单独允许无痕或 InPrivate 访问。")
            .accessibilityIdentifier("chromeCoverage")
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
        Section("专注提醒") {
          Toggle("专注结束时提醒", isOn: $reminders.enabled)
          Toggle("播放提示音", isOn: $reminders.sound)
          Toggle("连续专注切换时提醒", isOn: $reminders.switches)
            .disabled(!notifications.enabled)
          Button("发送测试通知") { Task { await notifications.sendTest() } }
          if let issue = notifications.issue { Text(issue).foregroundStyle(.orange) }
          Toggle("专注完成时撒花", isOn: $reminders.confettiEnabled)
            .accessibilityIdentifier("focusEndConfetti")
          Button("预览撒花") { notifications.celebration.play() }
            .accessibilityIdentifier("previewConfetti")
            .disabled(reduceMotion)
          if reduceMotion { Text("已开启系统「减少动态效果」，暂停撒花。").foregroundStyle(.secondary) }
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
        if sources.selectedSource == .apple { DisclosureGroup("单个日历只读检查") { CalendarCheck() } }
      }.formStyle(.grouped)
    }
    .frame(width: 520, height: 590)
    .onAppear { monitor.synchronizeCalendarAccess() }
    .onChange(of: enabled) {
      requestFailed = false
      monitor.synchronizeCalendarAccess()
      requesting = enabled && monitor.access == .needsAuthorization
    }
    .task(id: enabled && notifications.enabled) {
      if enabled && notifications.enabled { await notifications.requestPermission() }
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

  @ViewBuilder
  private var cloudStatus: some View {
    if let last = monitor.lastSuccess {
      LabeledContent("最近成功刷新") {
        Text(last, format: .dateTime.month().day().hour().minute().second())
      }
      .accessibilityIdentifier("calendarLastSuccess")
    }
    if let deadline = monitor.temporaryEnd {
      LabeledContent("离线限制最迟解除") { Text(deadline, style: .time) }
    }
    if let issue = input.issue, !monitor.needsReconnect {
      Text(issue).foregroundStyle(.orange)
    }
    if let retry = monitor.retryAt {
      LabeledContent("下次重试") { Text(retry, format: .dateTime.hour().minute().second()) }
    }
    HStack {
      if !monitor.needsReconnect {
        Button("立即刷新") { monitor.requestRefresh() }
          .disabled(monitor.isRefreshing || monitor.retryAt != nil)
          .accessibilityIdentifier("refreshCalendar")
      }
      if monitor.readFailed {
        Button(monitor.needsReconnect ? "重新连接…" : "检查日历设置…") { showSources = true }
          .accessibilityIdentifier("repairCalendar")
      }
    }
  }

  private var permissionMessage: String {
    if sources.selectedSource == nil { return "请选择日历来源。" }
    if sources.selectedSource != .apple {
      return enabled ? monitor.refreshSummary : "日历联动已关闭。"
    }
    if requestFailed && monitor.access == .needsAuthorization { return "日历授权请求失败，请重试。" }
    switch monitor.access {
    case .granted: return "日历权限已授予"
    case .denied: return "日历权限被拒绝或受限，请在系统设置中重新授权。"
    case .disabled: return "日历联动已关闭。"
    case .needsAuthorization: return "需要日历完全访问权限，请点击下方按钮授权。"
    }
  }
}
