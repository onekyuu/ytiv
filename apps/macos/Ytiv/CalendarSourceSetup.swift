import SwiftUI

extension CalendarSource {
  var name: String {
    switch self {
    case .apple: return "Apple 日历"
    case .google: return "Google Calendar"
    case .outlook: return "Outlook"
    case .notion: return "Notion"
    }
  }
}

struct CalendarSourceSetup: View {
  let input: CalendarInput
  @Environment(\.dismiss) private var dismiss
  @State private var source: CalendarSource?
  @State private var candidate: CloudCalendarFeed.Selection?
  @State private var selected = Set<String>()
  @State private var token = ""
  @State private var database = ""
  @State private var schema: NotionCalendar.Schema?
  @State private var dateID: String?
  @State private var notesID: String?
  @State private var errorMessage: String?
  @State private var work: Task<Void, Never>?
  @State private var disconnecting = false

  private func available(_ choice: CalendarSource) -> Bool {
    if input.sources.connection(for: choice) != nil { return true }
    switch choice {
    case .google: return DesktopCalendarClient.google.clientID != nil
    case .outlook: return DesktopCalendarClient.microsoft.clientID != nil
    case .apple, .notion: return true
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
            schema = nil
            dateID = nil
            notesID = nil
            token = ""
            database = ""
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
      if !available(.google) || !available(.outlook) {
        Text("灰色选项尚未配置客户端 ID。其他来源可正常使用。").font(.caption).foregroundStyle(.secondary)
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
              try await input.cloud.confirm(
                candidate, resourceIDs: selected.sorted(), dateID: dateID, notesID: notesID)
              dismiss()
            }
          }
          .disabled(
            work != nil || selected.isEmpty || (candidate.source == .notion && dateID == nil)
          )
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
        Text("已连接 · 已选 \(saved.resourceIDs.count) 个日历或数据源")
        HStack {
          Button("使用已保存的选择") {
            run {
              try await input.cloud.activate(source)
              dismiss()
            }
          }
          Button(source == .notion ? "修改日期和备注列…" : "修改日历选择…") {
            run {
              let editing = try await input.cloud.edit(source)
              let validIDs = Set(editing.resources.map(\.id))
              selected = Set(saved.resourceIDs).intersection(validIDs)
              if source == .notion, let id = selected.first {
                let fields = try await input.cloud.properties(for: id, in: editing)
                schema = fields
                dateID =
                  fields.dates.contains { $0.id == saved.datePropertyID }
                  ? saved.datePropertyID : nil
                notesID =
                  fields.notes.contains { $0.id == saved.notesPropertyID }
                  ? saved.notesPropertyID : nil
              }
              candidate = editing
            }
          }.accessibilityIdentifier("manageCalendarResources")
          Button("断开连接…", role: .destructive) { disconnecting = true }
        }
        Divider()
      }
      if source == .notion {
        Text("将数据库共享给只读内部连接。只读取有起止时间的页面，不包含 Notion Calendar 聚合的外部日历。更换数据库时请重新输入令牌和数据库 ID。")
        SecureField("内部连接令牌", text: $token).accessibilityIdentifier("notionToken")
        TextField("数据库 ID", text: $database)
        Button("读取数据源") {
          run {
            let result = try await input.cloud.discoverNotion(token: token, databaseID: database)
            token = ""
            candidate = result
          }
        }.disabled(token.isEmpty || database.isEmpty).accessibilityIdentifier("loadNotion")
      } else {
        let client: DesktopCalendarClient = source == .google ? .google : .microsoft
        if client.clientID == nil {
          Text("此版本未配置 \(source.name) 客户端 ID。请按 Mac 开发说明配置并重新构建。")
        } else {
          Button("在浏览器中授权 \(source.name)") {
            run { candidate = try await input.cloud.authorize(client, browser: LoopbackBrowser()) }
          }
          Text("授权后选择要读取的日历。仅申请读取权限。").foregroundStyle(.secondary)
        }
      }
    }
  }

  @ViewBuilder
  private func resources(_ candidate: CloudCalendarFeed.Selection) -> some View {
    if candidate.resources.isEmpty { Text("没有可读取的日历或数据源。") }
    if candidate.source == .notion {
      ForEach(candidate.resources) { resource in
        Button(resource.name + (selected.contains(resource.id) ? " ✓" : "")) {
          selected = [resource.id]
          schema = nil
          dateID = nil
          notesID = nil
          run {
            let fields = try await input.cloud.properties(for: resource.id, in: candidate)
            schema = fields
            if fields.dates.count == 1 { dateID = fields.dates.first?.id }
          }
        }
      }
      if let schema {
        if schema.dates.isEmpty { Text("该数据源没有日期列。") }
        Picker("日期列", selection: $dateID) {
          Text("请选择").tag(String?.none)
          ForEach(schema.dates) { Text($0.name).tag(Optional($0.id)) }
        }
        Picker("备注列", selection: $notesID) {
          Text("不读取").tag(String?.none)
          ForEach(schema.notes) { Text($0.name).tag(Optional($0.id)) }
        }
      }
    } else {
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
