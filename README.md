# Ytiv

Ytiv 是一款根据日历自动切换专注模式的桌面应用，支持 macOS 和 Windows。你可以为写作、学习或会议分别设置允许使用的应用和网站。日程开始时规则自动生效，结束时自动解除。

Ytiv 取自 **Your Time Is Valuable** 的首字母。

## 功能

- 按**日历名称**或日程标题、备注中的**标签**匹配模式。标签优先，同一时间只启用一个模式。
- 为 **桌面应用**和 **Chrome 网站**分别设置黑名单或白名单。Ytiv 会尝试隐藏受限的前台应用，保留进程和未保存的内容。
- 需要短暂访问时，可以**临时放行**单个应用或网站，默认持续 3 分钟。也可以**提前结束**本次专注，后续重复日程不受影响。

第四阶段开发版已加入[聚焦标签页拦截](openspec/changes/refine-chrome-focused-tab-blocking/tasks.md)和[专注结束提醒](openspec/changes/add-focus-end-notifications/tasks.md)。后台页面保留原状，切回时检查。连续日程会提示切换。已发布的旧版本不包含这些变更。

## 安装

### macOS 14 及以上版本（Apple 芯片和 Intel）

从 [GitHub Releases](https://github.com/onekyuu/ytiv/releases/latest) 下载 DMG，将 Ytiv 拖入「应用程序」，推出磁盘映像后打开 Ytiv。

当前安装包使用本地签名，未经 Apple 公证。若 macOS 阻止首次启动，请先核对下载来源和校验值，再参考 [Apple 的应用安全说明](https://support.apple.com/zh-cn/102445)。

### Windows 11 x64

第四阶段仅提供精简版。按 [Windows 安装说明](docs/windows-installation.md)构建并运行当前用户安装包。缺少 .NET 10 桌面运行时 x64 时，安装器会征求同意并引导安装。安装包未签名，请核对来源和 SHA256 校验值。部分[真实环境验收](openspec/changes/add-windows-desktop/tasks.md)仍在进行中。

## 快速开始

下面以 macOS 上每天上午写作时限制使用「信息」为例。Windows 用户请参阅 [Windows 桌面入门](docs/windows-desktop.md)。

1. 在 Ytiv 的「设置与连接 → 选择日历来源」中选择 Apple 日历，开启自动专注并按提示授权。
2. 按 ⌘N 新建「写作」模式，在「日程标签」中填入 `#write`，将「信息」加入应用黑名单并保存。
3. 在 Apple 日历中创建一条每天 09:00 到 10:00 重复的日程，标题为「撰写报告 #write」。

09:00 起，切换到「信息」时，Ytiv 会隐藏它并显示剩余专注时间。10:00 后即可正常使用。关闭 Ytiv 主窗口后，专注仍会在菜单栏中运行。

如需限制特定网站，请先在「设置与连接」中[安装 Chrome 扩展](extensions/chrome/README.md#mac-安装与检查)，再将域名（如 `youtube.com`）加入「写作」模式的网站黑名单。受限网页会跳转到拦截页，请提前保存草稿。

## 日历来源

| 来源 | 接入方式 |
| --- | --- |
| Apple 日历（仅 macOS） | 授予 macOS 日历完全访问权限。Ytiv 仅读取日程 |
| Google Calendar | 配置 Google 桌面客户端 ID，在浏览器中授权 |
| Outlook | 配置 Microsoft 桌面客户端 ID，在浏览器中授权 |
| Notion | 将数据库共享给只读内部连接，选择数据源和日期列。仅读取有明确起止时间的页面，不包含 Notion Calendar 的完整聚合视图 |

macOS v0.2.0 安装包未配置 Google 和 Microsoft 客户端 ID。使用这两个来源时，macOS 需[配置客户端 ID 并从源码构建](apps/macos/README.md#云端日历开发配置)，Windows 需在启动前[设置环境变量](docs/windows-development.md#6-接入云端日程)。

每台设备同时只使用一个来源。切换时保留其他来源的授权和选择，切回时可直接复用有效授权。日程标题和备注在本机匹配，不会发送给 Chrome。macOS 使用钥匙串保存云端令牌，Windows 使用当前用户的 DPAPI 保护凭据。

更多 Mac 操作见[macOS 使用指南](docs/usage.md)，包括日历刷新、离线行为、临时放行和连接恢复。

## 构建与测试

双平台内测包、版本标签和 GitHub Release 草稿的操作见[双平台构建与发布](docs/release.md)。

Windows 用户请按 [Windows 开发说明](docs/windows-development.md#4-还原构建和测试)使用 .NET 10 SDK 构建并测试。

在 macOS 上安装 Xcode、Node.js 和 npm，退出正在运行的 Ytiv，然后在仓库根目录执行以下命令。

```sh
xcrun swift test --package-path packages/FocusCore
npm --prefix extensions/chrome ci
npm --prefix extensions/chrome test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath apps/macos/build build test
```

构建产物位于 `apps/macos/build/Build/Products/Debug/Ytiv.app`。详细环境、联调和打包步骤见 [macOS 开发说明](docs/macos-development.md)。

## 项目结构

- [macOS 客户端](apps/macos/README.md)包含 SwiftUI 界面、日历接入、应用限制和本机通信宿主。
- [Windows 客户端](apps/windows/)包含 WPF 界面、专注规则、云端日历接入和本机通信宿主。
- [FocusCore](packages/FocusCore/README.md)负责 macOS 端的日程匹配、模式选择和放行规则。
- [Chrome 扩展](extensions/chrome/README.md)负责网站限制，通过 Native Messaging 与客户端通信。
- [测试数据](fixtures/README.md)提供各模块共用的日程、域名和通信样例。
