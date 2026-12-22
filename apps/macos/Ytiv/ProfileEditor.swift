import FocusCore
import SwiftUI
import UniformTypeIdentifiers

struct ProfileEditor: View {
  let library: ProfileLibrary
  let editingActive: Bool
  let loadCalendarNames: () async throws -> [String]
  @State private var fields: ProfileFields
  @State private var pickingCalendars = false
  @State private var pickingApps = false
  @State private var pickerMessage: String?

  init(
    library: ProfileLibrary, profile: FocusProfile, editingActive: Bool,
    loadCalendarNames: @escaping () async throws -> [String]
  ) {
    self.loadCalendarNames = loadCalendarNames
    self.library = library
    self.editingActive = editingActive
    _fields = State(initialValue: ProfileFields(profile: profile))
  }

  var body: some View {
    let profile = fields.value
    VStack(spacing: 0) {
      HStack {
        Text(library.profiles.contains { $0.id == profile.id } ? "编辑模式" : "新建模式")
          .font(.title3.bold())
        Spacer()
        Button("取消", action: library.cancel).keyboardShortcut(.cancelAction)
        Button("保存") { library.save(profile) }
          .keyboardShortcut(.defaultAction)
          .disabled(profile.validationIssue != nil)
          .accessibilityIdentifier("saveProfile")
      }.padding(18)
      Divider()
      Form {
        if editingActive { Text("本次专注沿用开始时的规则，修改将在下次生效。").foregroundStyle(.secondary) }
        Section {
          TextField("模式名称", text: $fields.profile.name, prompt: Text("例如 深度工作"))
            .accessibilityIdentifier("profileName")
          Toggle("启用模式", isOn: $fields.profile.isEnabled)
        }
        Section {
          LabeledContent("所属日历") {
            Button {
              pickingCalendars = true
            } label: {
              Label("选择日历…", systemImage: "calendar.badge.plus")
            }
            .accessibilityIdentifier("pickCalendars")
            .sheet(isPresented: $pickingCalendars) {
              CalendarPicker(selection: $fields.profile.calendars, load: loadCalendarNames)
            }
          }
          ForEach(fields.profile.calendars, id: \.self) { name in
            HStack {
              Text(verbatim: name)
              Spacer()
              Button {
                fields.profile.calendars.removeAll { $0 == name }
              } label: {
                Image(systemName: "minus.circle")
              }
              .buttonStyle(.borderless)
              .accessibilityLabel("移除日历 " + name)
            }
          }
          TextField("日程标签", text: $fields.tagText, prompt: Text("#专注"))
            .accessibilityIdentifier("tags")
        } header: {
          Label("触发条件", systemImage: "calendar")
        } footer: {
          Text("日程属于所选日历，或标题、备注含完整 #标签，均可触发。标签优先。两项留空时不自动触发。")
        }
        Section {
          policy("应用限制", selection: $fields.profile.applicationMode)
          ForEach(fields.profile.appIDs, id: \.self) { id in
            HStack {
              ApplicationLabel(id: id)
              Spacer()
              Button {
                fields.profile.appIDs.removeAll { $0 == id }
              } label: {
                Image(systemName: "minus.circle")
              }
              .buttonStyle(.borderless)
              .accessibilityLabel("移除 " + id)
            }
          }
          Button {
            pickingApps = true
          } label: {
            Label("添加应用…", systemImage: "plus.circle")
          }
          .accessibilityIdentifier("pickApps")
          if let pickerMessage { Text(pickerMessage).foregroundStyle(.red) }
        }
        Section {
          policy("网站限制", selection: $fields.profile.websiteMode)
          TextField("域名", text: $fields.domainText, prompt: Text("chatgpt.com, youtube.com"))
            .accessibilityIdentifier("domains")
          if profile.websiteMode == .allow {
            VStack(alignment: .leading, spacing: 6) {
              Text("允许的页面（每行一个完整网址）")
              TextEditor(text: $fields.pageText)
                .frame(minHeight: 60, maxHeight: 100)
                .accessibilityLabel("允许的页面")
                .accessibilityIdentifier("allowedPages")
              Text("只看单个视频时，请粘贴视频链接，不要在域名栏添加整站。")
                .font(.caption).foregroundStyle(.secondary)
            }
          }
        } footer: {
          Text("域名包含子域名。启用网站限制后，受限标签页会重定向，未提交的内容可能丢失。")
            .accessibilityIdentifier("redirectNotice")
        }
      }
      .formStyle(.grouped)
      if let issue = library.errorMessage ?? profile.validationIssue {
        Text(issue).foregroundStyle(.secondary).padding(12)
      }
    }
    .frame(width: 560, height: 600)
    .fileImporter(
      isPresented: $pickingApps, allowedContentTypes: [.applicationBundle],
      allowsMultipleSelection: true
    ) { result in
      do {
        let rejected = fields.addApplications(try result.get())
        pickerMessage = rejected.isEmpty ? nil : "无法识别 " + rejected.joined(separator: "、")
      } catch {
        pickerMessage = error.localizedDescription
      }
    }
    .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
  }

  private func policy(_ title: String, selection: Binding<ListMode>) -> some View {
    Picker(title, selection: selection) {
      ForEach(ListMode.allCases, id: \.self) { mode in
        Text(mode.title).tag(mode)
      }
    }.pickerStyle(.segmented)
  }
}

extension ListMode {
  var title: String {
    switch self {
    case .unrestricted: "不限制"
    case .allow: "白名单"
    case .block: "黑名单"
    }
  }
}

struct ApplicationLabel: View {
  let id: String

  var body: some View {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
      HStack {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
          .resizable().frame(width: 22, height: 22)
        Text(url.deletingPathExtension().lastPathComponent)
      }.help(id)
    } else {
      Label(id, systemImage: "app.dashed")
    }
  }
}
