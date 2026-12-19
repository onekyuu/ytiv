import SwiftUI

struct CalendarPicker: View {
  @Binding var selection: [String]
  let load: () async throws -> [String]
  @Environment(\.dismiss) private var dismiss

  private enum Content {
    case loading
    case calendars([String])
    case denied, failed
  }
  @State private var content: Content = .loading

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("选择日历", systemImage: "calendar").font(.headline)
        Spacer()
        Button("完成") { dismiss() }
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("finishCalendarSelection")
      }
      Divider()
      switch content {
      case .loading:
        ProgressView("正在读取日历…").controlSize(.small)
      case .denied:
        Text("请在系统设置的「隐私与安全性 → 日历」中允许 Ytiv 完全访问，然后重新选择。也可以直接手动填写日历名称。")
          .accessibilityIdentifier("calendarPermissionRequired")
      case .failed:
        Text("无法读取日历列表，请稍后重试或手动填写名称。")
      case .calendars(let names) where names.isEmpty:
        Text("没有可选择的日历。可以先在 Apple 日历中新建，或手动填写名称。")
          .accessibilityIdentifier("calendarListEmpty")
      case .calendars(let names):
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            ForEach(names, id: \.self) { name in
              Toggle(name, isOn: isSelected(name)).toggleStyle(.checkbox)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 190)
        Text("可多选。按名称匹配，同名日历会一起生效。")
          .font(.callout).foregroundStyle(.secondary)
      }
    }
    .padding(20).frame(width: 380)
    .task {
      do {
        let names = try await load()
        let usable = names.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        content = .calendars(
          Set(usable).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
      } catch CocoaError.fileReadNoPermission {
        content = .denied
      } catch {
        if !Task.isCancelled { content = .failed }
      }
    }
  }

  private func isSelected(_ name: String) -> Binding<Bool> {
    Binding(
      get: { selection.contains(name) },
      set: { checked in
        if checked {
          if !selection.contains(name) { selection.append(name) }
        } else {
          selection.removeAll { $0 == name }
        }
      })
  }
}
