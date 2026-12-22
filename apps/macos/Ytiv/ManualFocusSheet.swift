import FocusCore
import SwiftUI

struct ManualFocusSheet: View {
  let monitor: FocusMonitor
  let profiles: [FocusProfile]
  @Environment(\.dismiss) private var dismiss
  @Environment(FocusNotifications.self) private var notifications
  @State private var selected: UUID
  @State private var scheduled = false
  @State private var start = Date.now.addingTimeInterval(5 * 60)
  @State private var minutes = "25"
  @State private var error: String?

  init(monitor: FocusMonitor, profiles: [FocusProfile], initial: UUID) {
    self.monitor = monitor
    self.profiles = profiles
    _selected = State(initialValue: initial)
  }

  private var scheduledStart: Date? {
    scheduled ? Date(timeIntervalSince1970: floor(start.timeIntervalSince1970 / 60) * 60) : nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("手动专注", systemImage: "timer").font(.title2.bold())
      Form {
        Picker("专注模式", selection: $selected) {
          ForEach(profiles) { Text($0.name).tag($0.id) }
        }
        Picker("开始时间", selection: $scheduled) {
          Text("立即开始").tag(false)
          Text("指定时间").tag(true)
        }.pickerStyle(.segmented)
        if scheduled {
          DatePicker("开始于", selection: $start, displayedComponents: [.date, .hourAndMinute])
            .accessibilityIdentifier("manualStart")
        }
        TextField("时长（分钟）", text: $minutes).accessibilityIdentifier("manualMinutes")
        TimelineView(.periodic(from: .now, by: 1)) { context in
          if let value = Int(minutes),
            let end = FocusSchedule.manualEnd(start: scheduledStart ?? context.date, minutes: value)
          {
            LabeledContent("预计结束", value: end.formatted(date: .abbreviated, time: .shortened))
          } else {
            Text("请输入有效的正整数分钟数。").foregroundStyle(.red)
          }
        }
      }
      Text("请保持 Ytiv 运行。新出现的日历专注优先，手动专注不顺延。")
        .font(.callout).foregroundStyle(.secondary)
      if let error { Text(error).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(scheduled ? "确认预约" : "立即开始") {
          guard let mode = profiles.first(where: { $0.id == selected }) else {
            error = "请选择已启用的模式。"
            return
          }
          error = monitor.planManual(mode, start: scheduledStart, minutes: Int(minutes) ?? 0)
          if error == nil {
            dismiss()
            if notifications.enabled { Task { await notifications.requestPermission() } }
          }
        }
        .accessibilityIdentifier("confirmManual")
        .keyboardShortcut(.defaultAction)
      }
    }.padding(24).frame(width: 430)
  }
}
