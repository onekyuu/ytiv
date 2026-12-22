import SwiftUI

@MainActor
@Observable
final class ChromeSetup {
  enum Status {
    case move, ready, removed
    case failure(String)
  }

  let installation: ChromeInstallation
  private(set) var edgeSetup: ChromeSetup?
  private weak var link: FocusMonitor.BrowserLink?

  func attach(_ connection: FocusMonitor.BrowserLink) {
    link = connection
    if case .ready = status { connection.enabled = true } else { connection.enabled = false }
  }
  private(set) var status: Status = .move
  var showWelcome = false
  private(set) var needsReload = false

  init(app: URL, support: URL, canInstall: Bool, edge: Bool = false) {
    installation = ChromeInstallation(app: app, support: support, edge: edge)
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
    if !edge {
      let other = ChromeSetup(app: app, support: support, canInstall: true, edge: true)
      edgeSetup = other
      if other.showWelcome { showWelcome = true }
    }
  }

  func install() {
    do {
      needsReload = try installation.install() == .updated
      status = .ready
      link?.enabled = true
    } catch { report(error) }
  }

  func remove() {
    do {
      try installation.remove()
      needsReload = false
      status = .removed
      link?.enabled = false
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
  let bridgeReady: Bool
  var openCalendar: (() -> Void)?
  @Environment(\.dismiss) private var dismiss
  @State private var confirmRemoval = false
  @State private var edge = false
  private var selected: ChromeSetup { edge ? setup.edgeSetup ?? setup : setup }
  private var browser: String { edge ? "Edge" : "Chrome" }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
        VStack(alignment: .leading, spacing: 3) {
          Text(openCalendar == nil ? "浏览器安装与修复" : "欢迎使用 Ytiv").font(.title.bold())
          Text("Your Time Is Valuable").foregroundStyle(.secondary)
        }
      }.padding(20)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if case .move = setup.status {
            Label("请先安装到「应用程序」", systemImage: "folder").font(.headline)
            Text("退出 Ytiv，把 Ytiv.app 拖到「应用程序」，再从那里打开，以便浏览器始终可以找到本机宿主。")
          } else {
            if let openCalendar {
              Label("用日历安排专注", systemImage: "calendar").font(.headline)
              Text("可在「当前状态」直接开始或预约手动专注。也可以连接日历并开启联动，用日历名称或 #标签 自动触发专注。")
              Button("设置日历…", action: openCalendar).accessibilityIdentifier("setupCalendar")
              Divider()
            }
            HStack {
              Button {
                edge = false
              } label: {
                Label("Google Chrome", systemImage: edge ? "circle" : "largecircle.fill.circle")
              }.accessibilityIdentifier("selectChrome")
              Button {
                edge = true
              } label: {
                Label("Microsoft Edge", systemImage: edge ? "largecircle.fill.circle" : "circle")
              }.accessibilityIdentifier("selectEdge")
            }
            ChromeConnectionStatus(monitor: monitor, bridgeReady: bridgeReady, edge: edge)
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
    .alert("移除 \(browser) 集成？", isPresented: $confirmRemoval) {
      Button("取消", role: .cancel) {}
      Button("确认移除", role: .destructive) { selected.remove() }
        .accessibilityIdentifier("confirmRemoval")
    } message: {
      Text("先在 \(browser) 中移除 Ytiv 扩展。保留专注模式及其他浏览器正在使用的文件。")
    }
  }

  @ViewBuilder private var integration: some View {
    switch selected.status {
    case .move: EmptyView()
    case .ready:
      if setup.needsReload || setup.edgeSetup?.needsReload == true {
        Label("扩展已更新，请在各浏览器的扩展管理页重新加载 Ytiv。", systemImage: "arrow.clockwise")
          .foregroundStyle(.orange)
      }
      Text(
        edge
          ? "1. 在 Edge 打开 edge://extensions，开启「开发人员模式」。"
          : "1. 在 Chrome 打开 chrome://extensions，开启「开发者模式」。"
      ).textSelection(.enabled)
      Text("2. 选择「加载未打包的扩展程序」或「加载解压缩的扩展」。复制下方路径，在选择窗口按 ⇧⌘G 粘贴并回车，选中 ChromeExtension 文件夹。")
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
      Text("3. 每个配置文件都要单独加载。请在扩展详情中单独允许无痕或 InPrivate 访问。网站限制期间，超过 10 秒未同步将临时限制 \(browser)。")
      HStack {
        Button("修复连接", action: selected.install)
        Button("移除集成…", role: .destructive) { confirmRemoval = true }
          .accessibilityIdentifier("removeIntegration")
      }
    case .removed:
      Text("\(browser) 集成未启用。启用后请在浏览器中加载扩展。")
      Button("安装 \(browser) 集成", action: selected.install).accessibilityIdentifier(
        "installIntegration")
    case .failure(let message):
      Text(message).foregroundStyle(.red).textSelection(.enabled)
      Button("修复连接", action: selected.install)
    }
  }
}
