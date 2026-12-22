import FocusCore
import SwiftUI

@MainActor
struct ProfileWindow: View {
  let library: ProfileLibrary
  let monitor: FocusMonitor
  let applicationGuard: ApplicationGuard
  let setup: ChromeSetup?
  let bridgeReady: Bool
  let loadCalendarNames: () async throws -> [String]
  @State private var openCalendarAfterWelcome = false
  @State private var showManual = false
  @State private var showConnection = false
  private enum RequestSheet: Identifiable, Hashable {
    case access(AccessTarget?)
    case end
    var id: Self { self }
  }
  @State private var requestSheet: RequestSheet?
  @State private var deletion: FocusProfile?

  var body: some View {
    @Bindable var library = library
    NavigationSplitView {
      List(selection: $library.selection) {
        Button {
          library.selection = nil
        } label: {
          Label("当前状态", systemImage: "timer")
        }.buttonStyle(.plain)
        Section("专注模式") {
          ForEach(library.profiles) { profile in
            HStack {
              Image(systemName: profile.isEnabled ? "scope" : "pause.circle")
                .foregroundStyle(profile.isEnabled ? Color.accentColor : .secondary)
              Text(profile.name).lineLimit(1)
            }
            .tag(profile.id)
            .contextMenu {
              Button("编辑") { library.edit(profile) }
              Button("复制") { library.duplicate(profile) }
              Button(profile.isEnabled ? "停用" : "启用") {
                library.setEnabled(!profile.isEnabled, id: profile.id)
              }
              Divider()
              Button("删除…", role: .destructive) { deletion = profile }
            }
          }
          .onMove(perform: library.move)
        }
      }
      .navigationSplitViewColumnWidth(min: 180, ideal: 216, max: 300)
      .safeAreaInset(edge: .bottom) {
        VStack(alignment: .leading, spacing: 14) {
          Divider()
          Button(action: library.create) { Label("新建模式", systemImage: "plus.circle") }
            .accessibilityIdentifier("createProfile")
            .disabled(library.loadFailed)
            .keyboardShortcut("n")
          Button {
            showConnection = true
          } label: {
            Label("设置与连接", systemImage: "gearshape")
          }
          .accessibilityIdentifier("scheduleSettings")
          .keyboardShortcut(",")
        }
        .buttonStyle(.plain)
        .padding([.horizontal, .bottom], 16)
      }
    } detail: {
      if library.loadFailed {
        ContentUnavailableView {
          Label("无法打开配置", systemImage: "exclamationmark.triangle")
        } description: {
          Text("请检查本地配置文件。现有文件不会被覆盖。")
        } actions: {
          Button("重新载入", action: library.reload)
        }
      } else if let profile = library.selected {
        detail(profile)
      } else if let session = monitor.current {
        Form {
          if let blocked = applicationGuard.interruption {
            interruptionBanner(blocked, session: session)
          }
          Section("正在专注") {
            Text(session.event.title).font(.title.bold()).accessibilityIdentifier("currentEvent")
            Text(session.profile.name).foregroundStyle(.secondary).accessibilityIdentifier(
              "currentMode")
            Text(monitor.countdown).font(.system(size: 42, weight: .medium, design: .rounded))
              .monospacedDigit()
            LabeledContent("结束时间") { Text(session.event.end, style: .time) }
            if let deadline = monitor.temporaryEnd {
              LabeledContent("离线限制最迟解除") { Text(deadline, style: .time) }
              Button("检查日历连接") { showConnection = true }
            }
          }
          Section {
            HStack {
              Button("临时放行…") { requestSheet = .access(nil) }
                .accessibilityIdentifier("temporaryAccess")
              Spacer()
              Button("提前结束…", role: .destructive) { requestSheet = .end }
                .accessibilityIdentifier("endSession")
            }
            ForEach(monitor.grants.keys.sorted { $0.label < $1.label }, id: \.self) { target in
              LabeledContent(target.label) {
                Text("已放行 · 剩余 \(monitor.grantSeconds(target)) 秒")
                  .accessibilityIdentifier("activeGrant")
              }
            }
          }
          Section { manualControls }
          rules(session.profile)
        }.formStyle(.grouped)
      } else {
        ContentUnavailableView {
          Label("当前空闲", systemImage: "timer")
        } description: {
          Text(idleMessage)
        } actions: {
          manualControls
          if monitor.access != .granted || monitor.readFailed {
            Button("设置日历") { showConnection = true }
          }
          Button("创建模式", action: library.create)
        }
      }
    }
    .onChange(of: library.profiles) { monitor.profilesChanged() }
    .frame(minWidth: 730, minHeight: 500)
    .sheet(isPresented: $showManual) {
      let choices = library.profiles.filter(\.isEnabled)
      if let first = choices.first {
        ManualFocusSheet(monitor: monitor, profiles: choices, initial: first.id)
      }
    }
    .sheet(item: $library.draft) { draft in
      ProfileEditor(
        library: library, profile: draft, editingActive: monitor.current?.profile.id == draft.id,
        loadCalendarNames: loadCalendarNames)
    }
    .sheet(
      isPresented: Binding(get: { setup?.showWelcome == true }, set: { setup?.showWelcome = $0 }),
      onDismiss: {
        if openCalendarAfterWelcome {
          openCalendarAfterWelcome = false
          showConnection = true
        }
      }
    ) {
      if let setup {
        SetupGuide(setup: setup, monitor: monitor, bridgeReady: bridgeReady) {
          openCalendarAfterWelcome = true
          setup.showWelcome = false
        }
      }
    }
    .sheet(isPresented: $showConnection) {
      ScheduleSettings(library: library, monitor: monitor, bridgeReady: bridgeReady, setup: setup)
    }
    .sheet(item: $requestSheet, onDismiss: monitor.cancelRequest) { request in
      if let session = monitor.current {
        switch request {
        case .access(let target):
          AccessSheet(
            monitor: monitor, minutes: library.accessMinutes, profile: session.profile,
            blockedTarget: target)
        case .end:
          EndSessionSheet(monitor: monitor, title: session.event.title)
        }
      }
    }
    .onChange(of: monitor.current?.event.id) { requestSheet = nil }
    .onChange(of: monitor.current?.profile.id) { requestSheet = nil }
    .onChange(of: monitor.requestedWebsite, initial: true) {
      guard let host = monitor.requestedWebsite else { return }
      monitor.requestedWebsite = nil
      if requestSheet == nil && !monitor.isAllowed(.website(host)) {
        requestSheet = .access(.website(host))
      }
    }
    .alert(
      "删除模式？",
      isPresented: Binding(
        get: { deletion != nil }, set: { if !$0 { deletion = nil } }
      ), presenting: deletion
    ) { profile in
      Button("确认删除", role: .destructive) { library.remove(profile.id) }
      Button("取消", role: .cancel) {}
    } message: { profile in
      Text("将删除「\(profile.name)」及其独立名单。")
    }
    .alert(
      "配置错误",
      isPresented: Binding(
        get: { library.errorMessage != nil && library.draft == nil },
        set: { if !$0 { library.errorMessage = nil } }
      )
    ) {
      Button("好") {}
    } message: {
      Text(library.errorMessage ?? "")
    }
  }

  @ViewBuilder private var manualControls: some View {
    if let plan = monitor.manual, !monitor.isManual {
      VStack(alignment: .leading, spacing: 6) {
        Text(
          "\(plan.profile.name) · \(plan.event.start.formatted(date: .abbreviated, time: .shortened)) – \(plan.event.end.formatted(date: .abbreviated, time: .shortened))"
        )
        Text(monitor.current == nil ? "已预约手动专注" : "日历专注优先，手动专注等待空档。")
          .foregroundStyle(.secondary)
        if !monitor.manualStarted {
          Button("取消预约", action: monitor.cancelManualReservation)
            .accessibilityIdentifier("cancelReservation")
        }
      }
    } else {
      Button {
        showManual = true
      } label: {
        Label("手动专注…", systemImage: "timer")
      }
      .buttonStyle(.borderedProminent)
      .accessibilityIdentifier("manualFocus")
      .disabled(monitor.current != nil || !library.profiles.contains(where: \.isEnabled))
      if monitor.current != nil && !monitor.isManual {
        Text("日历专注进行中，结束后可新建手动专注。").foregroundStyle(.secondary)
      }
    }
  }

  private var idleMessage: String {
    if let notice = monitor.manualNotice { return notice }
    if monitor.manual != nil { return "请保持 Ytiv 运行，退出后预约将取消。" }
    if monitor.access == .disabled && !library.profiles.contains(where: \.isEnabled) {
      return "请先创建或启用一个专注模式。"
    }
    if monitor.readFailed {
      return monitor.needsReconnect ? monitor.refreshSummary : "日历读取失败，稍后将自动重试。"
    }
    switch monitor.access {
    case .disabled: return "开启日历联动，让日程自动切换专注模式。"
    case .denied, .needsAuthorization: return "日历访问不可用，请重新授权。自动专注已暂停。"
    case .granted: return "当前没有匹配的日程。可用日历名称或 #标签 设置触发条件。"
    }
  }

  private func interruptionBanner(_ app: ApplicationGuard.Interruption, session: FocusSession)
    -> some View
  {
    Section {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: "lock.fill").foregroundStyle(.orange)
          Text("\(app.name) 暂时受限")
            .font(.headline).accessibilityIdentifier("interceptedApplication")
        }
        if monitor.browserRestricted(app.id) {
          Text("\(app.name) 扩展已超过 10 秒未同步，网站限制可能失效。")
            .accessibilityIdentifier("interceptionReason")
          Button("检查连接与修复方法") { showConnection = true }
            .accessibilityIdentifier("repairChrome")
        } else {
          let reason = session.profile.applicationMode == .allow ? "不在应用白名单中" : "在应用黑名单中"
          Text("「\(session.profile.name)」已启用，\(app.name) \(reason)。")
            .accessibilityIdentifier("interceptionReason")
        }
        Text("本次专注结束于 \(session.event.end.formatted(date: .abbreviated, time: .shortened))")
          .foregroundStyle(.secondary).accessibilityIdentifier("interceptionEnd")
        if app.needsManualSwitch {
          Text("暂时无法切离\(app.name)，请手动返回专注任务。")
            .foregroundStyle(.secondary).accessibilityIdentifier("interceptionWarning")
        }
        HStack {
          Button("继续专注", action: applicationGuard.dismiss)
            .buttonStyle(.borderedProminent).accessibilityIdentifier("dismissInterception")
          Button("临时放行此应用…") { requestSheet = .access(.application(app.id)) }
            .accessibilityIdentifier("unlockInterceptedApp")
        }
      }.padding(.vertical, 6)
    }
  }

  private func detail(_ profile: FocusProfile) -> some View {
    Form {
      Section {
        HStack {
          Image(systemName: "scope").font(.largeTitle).foregroundStyle(.tint)
          VStack(alignment: .leading, spacing: 4) {
            Text(profile.name).font(.title2.bold())
            Text(profile.isEnabled ? "已启用" : "已停用").foregroundStyle(.secondary)
          }
          Spacer()
          Toggle(
            "启用模式",
            isOn: Binding(
              get: { profile.isEnabled },
              set: { library.setEnabled($0, id: profile.id) }
            )
          ).toggleStyle(.switch).labelsHidden().accessibilityIdentifier("enableProfile")
        }.padding(.vertical, 6)
      }
      Section("触发条件") {
        if !profile.calendars.isEmpty {
          LabeledContent("日历", value: profile.calendars.joined(separator: "、"))
        }
        if !profile.tags.isEmpty {
          LabeledContent("标签", value: profile.tags.joined(separator: "  "))
        }
        if profile.tags.isEmpty && profile.calendars.isEmpty {
          Text("未设置触发条件").foregroundStyle(.secondary)
        }
      }
      rules(profile)
      Button("删除模式…", role: .destructive) { deletion = profile }
        .accessibilityIdentifier("deleteProfile")
    }
    .formStyle(.grouped)
    .toolbar {
      Button {
        library.duplicate(profile)
      } label: {
        Label("复制", systemImage: "doc.on.doc")
      }
      .accessibilityIdentifier("duplicateProfile")
      Button("编辑") { library.edit(profile) }.accessibilityIdentifier("editProfile")
    }
  }

  @ViewBuilder
  private func rules(_ profile: FocusProfile) -> some View {
    Section("限制规则") {
      LabeledContent("应用", value: profile.applicationMode.title)
      ForEach(profile.appIDs, id: \.self) { id in ApplicationLabel(id: id) }
      LabeledContent("网站", value: profile.websiteMode.title)
      if !profile.domains.isEmpty {
        Text(profile.domains.joined(separator: "、")).textSelection(.enabled)
      }
      if profile.websiteMode == .allow, let pages = profile.allowedPages, !pages.isEmpty {
        Text(verbatim: pages.joined(separator: "\n")).textSelection(.enabled)
      }
    }
  }
}
