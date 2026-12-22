import SwiftUI

extension CalendarSource {
  var name: String {
    switch self {
    case .apple: return "Apple 日历"
    case .google: return "Google Calendar"
    case .caldav: return "CalDAV"
    }
  }
}

struct CalendarSourceSetup: View {
  let input: CalendarInput
  @Environment(\.dismiss) private var dismiss
  @State private var source: CalendarSource?
  @State private var candidate: CloudCalendarFeed.Selection?
  @State private var selected = Set<String>()
  @State private var errorMessage: String?
  @State private var work: Task<Void, Never>?
  @State private var disconnecting = false
  @State private var davServer = ""
  @State private var davUsername = ""
  @State private var davPassword = ""

  private func available(_ choice: CalendarSource) -> Bool {
    if input.sources.connection(for: choice) != nil { return true }
    switch choice {
    case .google: return CalendarOAuth.configuredClient != nil
    case .apple, .caldav: return true
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("日历来源").font(.title2.bold())
      Text("同一时间仅使用一个来源。确认切换前，当前来源继续生效。").foregroundStyle(.secondary)
      HStack {
        ForEach(CalendarSource.allCases, id: \.self) { choice in
          Button {
            source = choice
            candidate = nil
            selected = []
            davPassword = ""
            errorMessage = nil
          } label: {
            Label(choice.name, systemImage: choice == source ? "largecircle.fill.circle" : "circle")
              .foregroundStyle(choice == source ? Color.accentColor : .primary)
          }
          .disabled(!available(choice))
          .accessibilityAddTraits(choice == source ? .isSelected : [])
          .accessibilityIdentifier("source-" + choice.rawValue)
        }
      }.disabled(work != nil)
      if source == .caldav {
        Text("开启自动专注后，CalDAV 日程通常每 1 分钟刷新一次。")
          .font(.caption).foregroundStyle(.secondary)
      } else if !available(.google) {
        Text("此版本的 Google 授权配置不完整，仍可使用 Apple 日历或 CalDAV。").font(.caption).foregroundStyle(
          .secondary)
      }
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          if let source {
            if let candidate {
              resources(candidate)
            } else {
              setup(source)
            }
          } else {
            Text("当前来源  " + (input.sources.selectedSource?.name ?? "未选择"))
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.disabled(work != nil)
      if let errorMessage {
        Text(errorMessage).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Button("取消") {
          work?.cancel()
          dismiss()
        }
        .keyboardShortcut(.cancelAction).accessibilityIdentifier("cancelCalendarSetup")
        if work != nil { ProgressView().controlSize(.small) }
        Spacer()
        if let candidate {
          Button("确认使用") {
            run {
              try await input.cloud.confirm(candidate, resourceIDs: selected.sorted())
              dismiss()
            }
          }
          .disabled(work != nil || selected.isEmpty)
          .keyboardShortcut(.defaultAction)
        }
      }
    }
    .padding(20).frame(width: 600, height: 455)
    .onAppear { source = input.sources.selectedSource }
    .onDisappear { work?.cancel() }
    .confirmationDialog("断开此来源将删除本机保存的授权和选择。", isPresented: $disconnecting) {
      Button("断开连接", role: .destructive) {
        guard let source else { return }
        run {
          try await input.sources.disconnect(source)
          dismiss()
        }
      }
    }
  }

  @ViewBuilder
  private func setup(_ source: CalendarSource) -> some View {
    if source == .apple {
      Text("使用系统日历中已授权的日程。")
      Button("使用 Apple 日历") {
        run {
          if input.sources.enabled && CalendarAccess.system != .granted {
            guard try await input.apple.requestFullAccess() else {
              throw CocoaError(.fileReadNoPermission)
            }
          }
          try Task.checkCancellation()
          try input.sources.select(.apple)
          dismiss()
        }
      }
    } else {
      if let saved = input.sources.connection(for: source) {
        Text("已连接 · 已选 \(saved.resourceIDs.count) 个日历")
        HStack {
          Button("使用已保存的选择") {
            run {
              try await input.cloud.activate(source)
              dismiss()
            }
          }
          Button("修改日历选择…") {
            run {
              let editing = try await input.cloud.edit(source)
              let validIDs = Set(editing.resources.map(\.id))
              selected = Set(saved.resourceIDs).intersection(validIDs)
              candidate = editing
            }
          }.accessibilityIdentifier("manageCalendarResources")
          Button("断开连接…", role: .destructive) { disconnecting = true }
        }
        Divider()
      }
      if source == .caldav {
        Text("填写日历服务提供的 HTTPS 地址、用户名和专用密码。WPS 用户可在日历设置中生成。")
          .font(.callout).foregroundStyle(.secondary)
        Grid(alignment: .leading, verticalSpacing: 8) {
          GridRow {
            Text("服务器")
            TextField("服务器", text: $davServer, prompt: Text("https://caldav.wps.cn"))
              .accessibilityIdentifier("davServer")
          }
          GridRow {
            Text("用户名")
            TextField("CalDAV 用户名", text: $davUsername).accessibilityIdentifier("davUsername")
          }
          GridRow {
            Text("专用密码")
            SecureField("CalDAV 专用密码", text: $davPassword).accessibilityIdentifier("davPassword")
          }
        }
        Button("测试连接并读取日历") {
          guard
            let account = try? CalDAVAccount(
              server: davServer, username: davUsername, password: davPassword)
          else {
            errorMessage = "请检查 HTTPS 服务器地址、用户名和专用密码。"
            return
          }
          run {
            candidate = try await input.cloud.prepareCalDAV(account)
            davPassword = ""
          }
        }
        .disabled(davServer.isEmpty || davUsername.isEmpty || davPassword.isEmpty)
        .accessibilityIdentifier("connectDAV")
        Text("只读访问。确认使用后，凭据保存在本机钥匙串中。").font(.caption).foregroundStyle(.secondary)
      } else if CalendarOAuth.configuredClient == nil {
        Text("此版本的 Google 授权配置不完整，请安装已配置的版本。")
      } else {
        Button("在浏览器中授权 \(source.name)") {
          run { candidate = try await input.cloud.authorize(browser: LoopbackBrowser()) }
        }
        Text("授权后选择要读取的日历。仅申请读取权限。").foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder
  private func resources(_ candidate: CloudCalendarFeed.Selection) -> some View {
    if candidate.resources.isEmpty { Text("没有可读取的日历。") }
    let counts = Dictionary(grouping: candidate.resources, by: \.name).mapValues(\.count)
    ForEach(candidate.resources) { resource in
      Toggle(
        resource.name,
        isOn: Binding(
          get: { selected.contains(resource.id) },
          set: { enabled in
            if enabled { selected.insert(resource.id) } else { selected.remove(resource.id) }
          }))
      if counts[resource.name, default: 0] > 1 {
        Text(resource.id).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func run(_ action: @escaping @MainActor () async throws -> Void) {
    guard work == nil else { return }
    errorMessage = nil
    work = Task { @MainActor in
      defer { work = nil }
      do {
        try await action()
      } catch is CancellationError {
        errorMessage = "已取消授权。"
      } catch {
        errorMessage =
          (error as? CalendarAPIError)?.errorDescription ?? (error as? CalendarCredentialError)?
          .errorDescription ?? "无法连接日历，请检查授权和网络后重试。"
      }
    }
  }
}
