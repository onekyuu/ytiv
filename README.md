# Ytiv

Ytiv 是一款为个人使用设计的 macOS 专注工具。你在 Apple 日历中安排时间，在 Ytiv 中配置专注模式。比如给一段日程加上 `#jp` 标签，到点后只允许使用 Obsidian、mpz、mpv 和 Chrome 中的 ChatGPT，日程结束后解除限制。

**当前进度为 Phase 0，仓库初始化。** 仓库已建立模块目录和职责说明。尚无可运行的应用、Swift 包或浏览器扩展，也没有构建和测试命令。工程搭建属于 Phase 1。

## 第一版范围

- 根据日程标签或所属日历自动选择一个专注模式，标签优先。
- 独立配置应用和网站的黑白名单。Mac 客户端拦截受限前台应用，Chrome 扩展将受限标签页重定向到本地拦截页。
- 填写理由并连续长按 30 秒后，临时放行单个目标。默认放行 3 分钟。

第一版只在本机执行，暂不提供跨设备同步、使用统计或独立的番茄钟循环。

## 仓库导航

| 目录 | 职责 |
| --- | --- |
| [apps/macos](apps/macos/README.md) | SwiftUI 客户端、Apple 日历接入、应用拦截与本机通信宿主 |
| [packages/FocusCore](packages/FocusCore/README.md) | 可独立测试的日程匹配、名单和解锁规则 |
| [extensions/chrome](extensions/chrome/README.md) | TypeScript 和 Manifest V3 扩展、网站限制与拦截页 |
| [fixtures](fixtures/README.md) | 跨模块共用的域名和消息样例 |

## 开发环境检查

在 macOS 的仓库根目录运行以下命令。Xcode 提供 Swift 工具链，Node.js 和 npm 用于扩展开发。最后一条命令假定 Chrome 安装在系统的「应用程序」目录。

```sh
git --version
xcode-select -p
xcodebuild -version
xcrun swift --version
node --version
npm --version
plutil -extract CFBundleShortVersionString raw "/Applications/Google Chrome.app/Contents/Info.plist"
```

## 开发流程

功能开发采用 TDD。每次选一个行为，先写测试并运行，确认失败原因后完成最小实现，再复跑用例和相关回归测试。
