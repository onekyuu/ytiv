import FocusCore
import SwiftUI
import UniformTypeIdentifiers

extension AccessTarget {
  var label: String {
    switch self {
    case .application(let id):
      return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension()
        .lastPathComponent ?? id
    case .website(let host):
      return host
    }
  }
}

struct AccessSheet: View {
  let monitor: FocusMonitor
  let minutes: Int
  let profile: FocusProfile
  let blockedAppID: String?
  @State private var website = true
  @State private var domain = ""
  @State private var application: AccessTarget?
  @State private var choosingApp = false
  @State private var selectionError: String?
  @State private var reason = ""
  @State private var pressing = false
  @State private var seconds = FocusExceptions.holdSeconds
  @Environment(\.dismiss) private var dismiss

  private var target: AccessTarget? {
    if let blockedAppID { return .application(blockedAppID) }
    return website ? FocusProfile.domain(domain).map(AccessTarget.website) : application
  }

  private var canRequest: Bool {
    guard let target, !monitor.isAllowed(target) else { return false }
    return FocusExceptions.hasReason(reason)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label("临时放行", systemImage: "lock.open").font(.title2.bold())
      Text("\(profile.name) · 仅放行一个目标，最多 \(minutes) 分钟。")
        .foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 12) {
        if let blockedAppID {
          Text(AccessTarget.application(blockedAppID).label)
            .font(.headline).accessibilityIdentifier("blockedTarget")
        } else {
          Picker("目标", selection: $website) {
            Text("网站").tag(true)
            Text("应用").tag(false)
          }.pickerStyle(.segmented)
          if website {
            TextField("网站域名", text: $domain, prompt: Text("例如 youtube.com"))
              .accessibilityIdentifier("accessHost").autocorrectionDisabled()
          } else {
            Button(application?.label ?? "选择应用…") { choosingApp = true }
            if let selectionError { Text(selectionError).foregroundStyle(.red) }
          }
        }
        TextField("本次使用理由（不保存）", text: $reason)
          .accessibilityIdentifier("exceptionReason").autocorrectionDisabled()
        Group {
          if let target, monitor.isAllowed(target) {
            Text("此目标已被允许，无需临时放行。")
          } else if website && !domain.isEmpty && target == nil {
            Text("请填写不含协议或路径的完整域名。")
          } else {
            Text("按住时请保持窗口在前台，松开后重新计时。")
          }
        }.foregroundStyle(.secondary).font(.callout)
      }.disabled(pressing)
      HStack {
        Button("取消") {
          cancel()
          dismiss()
        }
        .keyboardShortcut(.cancelAction).accessibilityIdentifier("cancelException")
        Spacer()
        Button(pressing ? "继续按住 · \(seconds) 秒" : "长按 \(FocusExceptions.holdSeconds) 秒放行") {
          finishIfReady()
        }
        .buttonStyle(
          HoldStyle(
            progress: 1 - Double(seconds) / Double(FocusExceptions.holdSeconds),
            onPress: pressChanged)
        )
        .disabled(!canRequest)
        .accessibilityIdentifier("holdAccess")
      }
    }
    .padding(24)
    .frame(width: 440)
    .onAppear {
      if profile.websiteMode == .block, profile.domains.count == 1, domain.isEmpty {
        domain = profile.domains[0]
      }
    }
    .fileImporter(isPresented: $choosingApp, allowedContentTypes: [.applicationBundle]) { result in
      do {
        let url = try result.get()
        application = Bundle(url: url)?.bundleIdentifier.map(AccessTarget.application)
        selectionError = application == nil ? "无法识别所选应用。" : nil
      } catch {
        selectionError = error.localizedDescription
      }
    }
    .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
    .task(id: pressing) {
      guard pressing else { return }
      while pressing && !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        finishIfReady()
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
    ) { _ in cancel() }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
    ) { _ in cancel() }
    .onDisappear {
      cancel()
      reason = ""
    }
  }

  private func pressChanged(_ down: Bool) {
    if down {
      guard canRequest, let target else { return }
      monitor.beginHold(target, reason: reason)
      pressing = true
    } else if pressing {
      finishIfReady()
      cancel()
    }
  }

  private func finishIfReady() {
    guard pressing else { return }
    seconds = monitor.secondsLeft
    guard seconds == 0, monitor.completeHold() else { return }
    pressing = false
    reason = ""
    dismiss()
  }

  private func cancel() {
    pressing = false
    seconds = FocusExceptions.holdSeconds
    monitor.cancelRequest()
  }
}

private struct HoldStyle: ButtonStyle {
  let progress: Double
  let onPress: (Bool) -> Void
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.headline.monospacedDigit())
      .foregroundStyle(.white)
      .frame(width: 196, height: 40)
      .background(Color.accentColor)
      .overlay(alignment: .leading) {
        Rectangle().fill(.white.opacity(0.24)).frame(width: 196 * progress)
      }
      .clipShape(RoundedRectangle(cornerRadius: 10))
      .opacity(enabled ? 1 : 0.5)
      .onChange(of: configuration.isPressed) { onPress(configuration.isPressed) }
  }
}
