# ![Your Time Is Valuable](design/readme-title.svg)

**简体中文** · [English](README.en.md) · [日本語](README.ja.md)

Ytiv 是一款根据日历自动切换专注模式的桌面应用，支持 macOS 和 Windows。你可以为写作、学习或会议分别设置允许使用的应用和网站。日程开始时规则自动生效，结束时自动解除。

> [!IMPORTANT]
> 本项目为个人自用小工具，所有代码和测试均由 AI 生成，无法保证软件没有 Bug 或其他质量问题。

> [!NOTE]
> **隐私声明**
>
> Ytiv 是一款本地专注工具。日程匹配、应用拦截和网站拦截都在本机完成。Ytiv 不会将你的个人资料、日程内容、浏览记录或解锁理由上传给开发者。
>
> 如果你选择连接 Google 日历，Ytiv 会联网访问 Google，完成授权并读取日程。选择 CalDAV 时，Ytiv 会通过 HTTPS 直连你填写的日历服务器。Windows 安装器也会在你同意后联网下载所需的 .NET 运行时。

## 功能

- 按**日历名称**或日程标题、备注中的**标签**匹配模式。标签优先，同一时间只启用一个模式。
- 为**桌面应用**和 **Chrome、Edge 网站**分别设置黑名单或白名单。macOS 会尝试隐藏受限应用，包括专注开始时已在后台显示的窗口，并遮挡仍然可见的受限窗口。Windows 会尝试最小化受限的前台窗口。两端均保留进程和未保存的内容。
- 网站白名单还可以[只允许指定网页或视频](docs/usage.md#只允许指定网页或视频)。例如，只放行一条 B 站视频时，在「允许的页面」粘贴完整链接，并从白名单移除覆盖该视频的整站域名。
- 需要短暂访问时，可以**临时放行**单个应用或网站，默认持续 3 分钟。也可以**提前结束**本次专注，后续重复日程不受影响。
- Chrome 和 Edge 只拦截当前聚焦的标签页。后台页面和音视频保持原状，切回时再检查。
- 专注自然结束或切换到下一项日程时，Ytiv 会发送系统通知。你可以在设置中关闭提醒或提示音。

## 安装

### macOS 14 及以上版本（Apple 芯片和 Intel）

1. 从 [GitHub Releases](https://github.com/onekyuu/ytiv/releases/latest) 下载以 `-macOS.dmg` 结尾的安装包和对应的 `.sha256` 文件。
2. 将这两个文件放入同一个空文件夹。在该文件夹打开「终端」，运行 `shasum -a 256 -c Ytiv-*-macOS.dmg.sha256`，确认对应安装包的结果为 `OK`。
3. 打开 DMG，将 Ytiv 拖入「应用程序」。推出磁盘映像，再从「应用程序」中双击 Ytiv。

#### 首次打开时被 macOS 拦截怎么办？

Ytiv 安装包使用固定自签名证书，未经 Apple 公证。从 v0.8.0 或更早的临时签名版升级时，系统可能再次请求日历或钥匙串授权。如果系统提示无法验证开发者或无法检查 Ytiv 是否包含恶意软件，请先确认下载来源可信、校验通过，再按以下步骤单独允许 Ytiv 打开。

1. 关闭警告窗口，保留「应用程序」中的 Ytiv。
2. 点击屏幕左上角的苹果菜单，选择 **系统设置 → 隐私与安全性**。
3. 向下滚动到 **安全性**，找到有关 Ytiv 的拦截提示，点击 **仍要打开**。如果先看到 **打开**，点击后再选 **仍要打开**。
4. 按系统提示输入 Mac 登录密码并确认。如果再次出现警告，核对应用名称为 Ytiv 后点击 **打开**。

按钮只在尝试打开后的一小时内显示。如果没看到，请回到「应用程序」再次双击 Ytiv，然后返回「隐私与安全性」查看。详见 [Apple 的操作指南](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

> [!WARNING]
> 如果校验失败，或系统明确提示 Ytiv 已损坏、会损坏电脑或包含恶意软件，请停止安装。无需关闭 macOS 的安全保护。参见 [Apple 的安全提示说明](https://support.apple.com/zh-cn/102445)。

### Windows 11 x64

从 [GitHub Releases](https://github.com/onekyuu/ytiv/releases/latest) 下载以 `-win-x64.exe` 结尾的精简安装包和对应的 `.sha256` 文件。安装包未签名，请按 [Windows 安装说明](docs/windows-installation.md)核对来源和校验值后再运行。缺少 .NET 10 桌面运行时 x64 时，安装器会征求同意并引导安装。部分[真实环境验收](openspec/changes/add-windows-desktop/tasks.md)仍在进行中。

## 快速开始

下面以 macOS 上每天上午写作时限制使用「信息」为例。Windows 用户请参阅 [Windows 桌面入门](docs/windows-desktop.md)。

1. 在 Ytiv 的「设置与连接 → 选择日历来源」中选择 Apple 日历，点「使用 Apple 日历」，开启自动专注并按提示授权。
2. 按 ⌘N 新建「写作」模式，在「日程标签」中填入 `#write`，将「信息」加入应用黑名单并保存。
3. 在 Apple 日历中创建一条每天 09:00 到 10:00 重复的日程，标题为「撰写报告 #write」。

09:00 起，切换到「信息」时，Ytiv 会隐藏它并显示剩余专注时间。10:00 后即可正常使用。关闭 Ytiv 主窗口后，专注仍会在菜单栏中运行。

### 手动专注

无需连接日历。先创建并启用一个模式，打开「当前状态 → 手动专注」，选择模式和分钟数，立即开始或指定日期与时间。确认前可以看到预计结束时间。

- 一次只能安排一段。专注进行中不能新建，尚未开始的预约可以取消。若与已知日历专注重叠，请调整时间，普通日程不影响预约。
- 预约后日历临时变化时，日历专注优先，手动专注只在剩余空档恢复，结束时间不顺延。关闭窗口后继续运行，彻底退出 Ytiv 会清除本次安排。

### Chrome 和 Microsoft Edge

在「设置与连接 → 安装与修复浏览器扩展」选择浏览器。使用 Edge 时先启用 Edge 集成，在 `edge://extensions` 打开开发人员模式并加载 Ytiv 导出的扩展目录。Chrome 使用 `chrome://extensions`。每个配置均须单独加载，无痕或 InPrivate 访问需另行授权。检查对应浏览器显示「已连接」。

如需限制特定网站，请先[安装浏览器扩展](extensions/chrome/README.md#mac-安装与检查)，再将域名（如 `youtube.com`）加入「写作」模式的网站黑名单。受限网页会跳转到拦截页，请提前保存草稿。

## 日历来源

| 来源 | 接入方式 |
| --- | --- |
| Apple 日历（仅 macOS） | 授予 macOS 日历完全访问权限。Ytiv 仅读取日程 |
| Google Calendar | 在「选择日历来源」中选择 Google，在浏览器中授权，勾选日历后点「确认使用」 |
| CalDAV | 使用服务商提供的 HTTPS 地址、用户名和专用密码直连。[以 WPS 日历为例](#通过-caldav-连接-wps-日历) |

正式安装包已包含 Google 日历授权配置，无需注册开发者账号或导入 JSON。自行构建请参阅 [Mac 配置](apps/macos/README.md#云端日历开发配置)或 [Windows 配置](docs/windows-development.md#6-接入云端日程)。

每台设备同时使用一个来源。切换来源会保留其他来源的授权和日历选择。日程标题和备注在本机匹配，不会发送给浏览器扩展。macOS 使用钥匙串保存日历凭据，Windows 使用当前用户的 DPAPI 保护凭据。

### 通过 CalDAV 连接 WPS 日历

1. **生成凭据。** 在电脑上登录 [WPS 日历网页版](https://365.kdocs.cn/rili/)，打开右上角「… → 设置」，滚动到底部，进入「CalDAV 设置」。如需选择设备，按提示选择后点「生成」。保留弹窗中的服务器地址、用户名和密码。
2. **填写连接信息。** 在 Ytiv 打开「设置与连接 → 选择日历来源 → CalDAV」。将上述三项分别填入「服务器」「用户名」「专用密码」。服务器地址使用 HTTPS，例如 `https://caldav.wps.cn`，以 WPS 显示的完整地址为准。请勿填写 WPS 登录密码。
3. **选择日历。** macOS 点「测试连接并读取日历」，Windows 点「连接并读取目录」。勾选需要的日历，点「确认使用」。回到设置，开启「按 CalDAV 自动专注」（macOS）或「按日历自动专注」（Windows）。
4. **验证联动。** 给一个已启用的模式设置日程标签 `#write`。在勾选的 WPS 日历中新建一条即将开始、有明确结束时间的日程「撰写报告 #write」。在 Ytiv 点「立即刷新」，确认刷新成功，等到开始时间检查模式是否生效。

Ytiv 以只读方式直连 WPS，读取正在进行和未来七天的日程，无需通过 Apple 日历同步，也不会补齐历史记录。重复日程需要服务器支持展开。详见[连接与故障排查](docs/usage.md#直连-caldav-日历)。

开启自动专注后，CalDAV 日程通常每 **1 分钟**刷新一次，Google 日历每 **5 分钟**刷新一次。Ytiv 在本机内存中缓存 CalDAV 日历地址，最多保留 5 分钟。如果持续断网，过期数据不会触发新专注，已有专注最迟在上次成功刷新十分钟后结束。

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
- [Chrome 和 Edge 扩展](extensions/chrome/README.md)负责网站限制，通过 Native Messaging 与客户端通信。
- [测试数据](fixtures/README.md)提供各模块共用的日程、域名和通信样例。
