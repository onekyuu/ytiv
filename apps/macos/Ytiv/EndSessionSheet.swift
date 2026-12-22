import FocusCore
import SwiftUI

struct EndSessionSheet: View {
  let monitor: FocusMonitor
  let title: String
  @Environment(\.dismiss) private var dismiss
  @State private var reason = ""
  @State private var waiting = false
  @State private var seconds = FocusExceptions.endWaitSeconds

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("提前结束本次专注", systemImage: "stop.circle").font(.title2.bold())
      Text(title).font(.headline).lineLimit(2)
      Text(monitor.isManual ? "只结束本次手动专注，不改变日历设置。" : "只跳过本次日程，不修改日历。其他匹配的日程或仍有效的手动专注会接替。")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if waiting {
        ProgressView(
          value: Double(FocusExceptions.endWaitSeconds - seconds),
          total: Double(FocusExceptions.endWaitSeconds))
        Text(seconds > 0 ? "还需等待 \(seconds) 秒" : "等待完成，请确认是否结束。")
          .monospacedDigit()
      } else {
        TextField("提前结束的理由（不保存）", text: $reason)
          .accessibilityIdentifier("endReason").autocorrectionDisabled()
      }
      HStack {
        Button("取消") {
          monitor.cancelRequest()
          dismiss()
        }.keyboardShortcut(.cancelAction).accessibilityIdentifier("cancelEnd")
        Spacer()
        if waiting {
          Button("确认结束", role: .destructive) {
            Task { await monitor.confirmEnd() }
          }
          .disabled(seconds > 0)
          .accessibilityIdentifier("confirmEnd")
        } else {
          Button("提交并等待 \(FocusExceptions.endWaitSeconds) 秒") {
            monitor.requestEnd(reason: reason)
            reason = ""
            waiting = true
          }
          .disabled(!FocusExceptions.hasReason(reason))
          .accessibilityIdentifier("requestEnd")
        }
      }
    }
    .padding(24).frame(width: 440)
    .task(id: waiting) {
      guard waiting else { return }
      while seconds > 0 && !Task.isCancelled {
        seconds = monitor.secondsLeft
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      }
    }
    .onDisappear {
      monitor.cancelRequest()
      reason = ""
    }
  }
}
