import SwiftUI

@MainActor
@Observable
final class ChromeSetup {
  enum Status {
    case move, ready, removed
    case failure(String)
  }

  let installation: ChromeInstallation
  private(set) var status: Status = .move
  var showWelcome = false
  private(set) var needsReload = false

  init(app: URL, support: URL, canInstall: Bool) {
    installation = ChromeInstallation(app: app, support: support)
    guard canInstall else {
      showWelcome = true
      return
    }
    do {
      let result = try installation.prepare()
      status = result == .removed ? .removed : .ready
      needsReload = result == .updated
      showWelcome = result == .installed || needsReload
    } catch {
      report(error)
      showWelcome = true
    }
  }

  func install() {
    do {
      needsReload = try installation.install() == .updated
      status = .ready
    } catch { report(error) }
  }

  func remove() {
    do {
      try installation.remove()
      needsReload = false
      status = .removed
    } catch { report(error) }
  }

  private func report(_ error: Error) {
    if let issue = error as? CocoaError, issue.code == .fileWriteFileExists {
      status = .failure("发现同名注册或修改过的扩展文件，已保留原内容。请先备份并移走冲突项，再点修复。\n" + (issue.filePath ?? ""))
    } else {
      status = .failure("安装操作未完成，请检查应用是否完整、用户目录是否可写。\n" + error.localizedDescription)
    }
  }
}

struct SetupGuide: View {
  let setup: ChromeSetup
  let monitor: FocusMonitor
  var openCalendar: (() -> Void)?
  @Environment(\.dismiss) private var dismiss
  @State private var confirmRemoval = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
        VStack(alignment: .leading, spacing: 3) {
          Text(openCalendar == nil ? "Chrome 安装与修复" : "欢迎使用 Ytiv").font(.title.bold())
          Text("Your Time Is Valuable").foregroundStyle(.secondary)
        }
      }.padding(20)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if case .move = setup.status {
            Label("请先安装到「应用程序」", systemImage: "folder").font(.headline)
            Text("退出 Ytiv，把 Ytiv.app 拖到「应用程序」，再从那里打开，以便 Chrome 始终可以找到本机宿主。")
          } else {
            if let openCalendar {
              Label("用 Apple 日历安排专注", systemImage: "calendar").font(.headline)
              Text("到「设置与连接」开启日历联动并按提示授权。Ytiv 仅读取日程。新建模式后，日历名称或 #标签 命中时会自动开始专注。")
              Button("设置日历…", action: openCalendar).accessibilityIdentifier("setupCalendar")
              Divider()
            }
            Label("连接 Chrome", systemImage: "globe").font(.headline)
            integration
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
      }
      Divider()
      HStack {
        Text("可随时从「设置与连接」打开安装说明。").foregroundStyle(.secondary)
        Spacer()
        Button(openCalendar == nil ? "完成" : "稍后再说") { dismiss() }
          .keyboardShortcut(.cancelAction).accessibilityIdentifier("skipSetup")
      }.padding(16)
    }
    .frame(width: 550, height: 570)
    .alert("移除 Chrome 集成？", isPresented: $confirmRemoval) {
      Button("取消", role: .cancel) {}
      Button("确认移除", role: .destructive) { setup.remove() }
        .accessibilityIdentifier("confirmRemoval")
    } message: {
      Text("先在 Chrome 中移除 Ytiv 扩展。此操作移除本机宿主注册和导出的扩展文件，保留专注模式。")
    }
  }

  @ViewBuilder private var integration: some View {
    switch setup.status {
    case .move: EmptyView()
    case .ready:
      if setup.needsReload {
        Label("扩展已更新，请在 Chrome 扩展管理页重新加载 Ytiv。", systemImage: "arrow.clockwise")
          .foregroundStyle(.orange)
      }
      Text(
        monitor.chromeIncognitoAllowed == nil
          ? "本机宿主和扩展文件已就绪，等待 Chrome 同步。"
          : "最近已收到 Chrome 同步。请在每个需要保护的配置文件中检查连接。"
      )
      .accessibilityIdentifier("setupStatus")
      Text("1. 在 Chrome 打开 chrome://extensions，开启「开发者模式」。").textSelection(.enabled)
      Text("2. 选择「加载已解压的扩展程序」。复制下方路径，在选择窗口按 ⇧⌘G 粘贴并回车，选中 ChromeExtension 文件夹。")
      HStack {
        Button("显示扩展文件夹") {
          NSWorkspace.shared.activateFileViewerSelecting([setup.installation.extensionDirectory])
        }.buttonStyle(.borderedProminent).accessibilityIdentifier("showChromeFolder")
        Button("复制文件夹路径") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(
            setup.installation.extensionDirectory.path, forType: .string)
        }
      }
      Text("3. 每个 Chrome 配置文件都要单独加载。要保护无痕窗口，请在扩展详情开启无痕访问。启用网站限制后，断开超过 10 秒将临时限制 Chrome。")
      HStack {
        Button("修复连接", action: setup.install)
        Button("移除集成…", role: .destructive) { confirmRemoval = true }
          .accessibilityIdentifier("removeIntegration")
      }
    case .removed:
      Text("已移除 Chrome 集成。若要按网站限制访问，请重新安装。")
      Button("安装 Chrome 集成", action: setup.install).accessibilityIdentifier("installIntegration")
    case .failure(let message):
      Text(message).foregroundStyle(.red).textSelection(.enabled)
      Button("修复连接", action: setup.install)
    }
  }
}
