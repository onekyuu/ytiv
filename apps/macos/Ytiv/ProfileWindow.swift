import FocusCore
import SwiftUI

@MainActor
struct ProfileWindow: View {
  let bridgeReady: Bool
  @State private var library = ProfileLibrary(url: settingsURL)
  @State private var showConnection = false
  @State private var deletion: FocusProfile?

  private static var settingsURL: URL {
    #if DEBUG
      if let folder = ProcessInfo.processInfo.environment["YTIV_UI_TEST_DIRECTORY"] {
        return URL(fileURLWithPath: folder).appendingPathComponent("settings.json")
      }
    #endif
    return URL.applicationSupportDirectory.appending(path: "Ytiv/settings.json")
  }

  var body: some View {
    @Bindable var library = library
    NavigationSplitView {
      List(selection: $library.selection) {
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
            Label("连接检查", systemImage: "cable.connector")
          }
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
      } else {
        ContentUnavailableView {
          Label("专注模式", systemImage: "scope")
        } description: {
          Text("为不同任务分别设置日历、标签和应用与网站名单。")
        } actions: {
          Button("创建模式", action: library.create).buttonStyle(.borderedProminent)
        }
      }
    }
    .navigationTitle("Ytiv")
    .frame(minWidth: 730, minHeight: 500)
    .sheet(item: $library.draft) { draft in
      ProfileEditor(library: library, profile: draft)
    }
    .sheet(isPresented: $showConnection) {
      VStack(alignment: .trailing) {
        ConnectionView(bridgeReady: bridgeReady)
        Button("完成") { showConnection = false }
          .keyboardShortcut(.cancelAction).padding([.bottom, .trailing])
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
      Section("限制规则") {
        LabeledContent("应用", value: profile.applicationMode.title)
        ForEach(profile.appIDs, id: \.self) { id in ApplicationLabel(id: id) }
        LabeledContent("网站", value: profile.websiteMode.title)
        if !profile.domains.isEmpty {
          Text(profile.domains.joined(separator: "、")).textSelection(.enabled)
        }
      }
      Text("当前版本仅保存配置，尚未执行日程匹配和拦截。")
        .font(.callout).foregroundStyle(.secondary)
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
}
