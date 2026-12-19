# Ytiv

Ytiv 取自 **Your Time Is Valuable** 的首字母，意为「你的时间很宝贵」。

Ytiv 是一款为个人使用设计的 macOS 专注工具。你在 Apple 日历中安排时间，在 Ytiv 中配置专注模式。比如给一段日程加上 `#jp` 标签，到点后只允许使用 Obsidian、mpz、mpv 和 Chrome 中的 ChatGPT，日程结束后解除限制。

**当前进度为 Phase 3，日程匹配与单模式选择。** 客户端可以新建、编辑、复制、启停、拖拽排序和删除模式。[FocusCore](packages/FocusCore/README.md) 可根据传入的日程和时间选出当前模式。客户端尚未将真实日历接入调度，不会自动启动专注、隐藏应用或限制网站。

## 配置一个专注模式

1. 打开 Ytiv，按 ⌘N 新建模式。输入「日语面试」，填入日历名称「日语学习」和标签 `#jp`。多项用逗号分隔，也可暂时留空。
2. 将应用限制设为白名单，从「添加应用」中多选 Obsidian、mpz、mpv 和 Google Chrome。网站限制单独设为白名单，填写 `chatgpt.com`。域名默认包含子域名，请省略协议、端口和路径。
3. 保存后在侧栏选择模式查看详情。复制得到的副本默认停用，修改副本不影响原模式。

模式和顺序存储在 `~/Library/Application Support/Ytiv/settings.json`。读取失败时保留原文件，先备份并检查文件再重新载入。侧栏「连接检查」保留了日历读取和本机通信状态检查。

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

客户端目标为 macOS 14 及以上。本机验证环境为 Xcode 26.2、Swift 6.2.3、Node.js 24 和 npm 11。仓库包含 Xcode 工程和共享方案，可直接构建。调整目标或源文件列表时，修改 `apps/macos/project.yml`，在该目录运行 `xcodegen generate` 并核对工程差异（本机使用 XcodeGen 2.44.1）。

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

## 构建与测试

以下命令均从仓库根目录执行。先退出其他 Ytiv 实例，避免占用本机通信端口。常规测试不会请求真实日历权限。

```sh
xcrun swift test --package-path packages/FocusCore
npm --prefix extensions/chrome ci
npm --prefix extensions/chrome test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath apps/macos/build build test
```

扩展测试会编译 TypeScript 并将可加载的扩展输出到 `extensions/chrome/dist/`。只重新构建扩展可运行 `npm --prefix extensions/chrome run build`。Xcode 生成的客户端和宿主分别是 `apps/macos/build/Build/Products/Debug/Ytiv.app` 和同目录的 `YtivHost`。

### 模式窗口测试

以下测试会启动客户端并操作前台窗口，使用独立临时配置。按系统提示允许 Xcode 执行界面测试，运行期间请勿操作测试窗口。

```sh
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath apps/macos/build test
```

### 可选的真机日历检查

准备一个名称唯一、未来 7 天内至少有一条非全天日程的测试日历。运行以下命令时将 `test` 替换为该日历名称。系统提示时需允许日历完全访问。应用仅查询指定日历的事件，不修改日历，不记录事件内容。该测试比对读取前后的事件标识、开始时间和修改时间。常规测试中此项默认跳过。

```sh
TEST_RUNNER_YTIV_TEST_CALENDAR=test xcodebuild \
  -project apps/macos/Ytiv.xcodeproj -scheme Ytiv \
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath apps/macos/build test -only-testing:YtivTests/LiveCalendarTests
```

也可启动客户端后在「连接检查」中输入测试日历名称，点击「授权并检查」。拒绝后可在「系统设置 → 隐私与安全性 → 日历」中更改授权。

### 使用独立 Chrome 配置验证连接

在同一个终端中依次执行以下步骤。宿主注册文件只写入新建的临时浏览器数据目录。Chrome 会按需启动宿主，宿主将握手请求转发给运行中的 Mac 客户端。扩展仅申请 `nativeMessaging` 权限。

```sh
profile="$(mktemp -d)" &&
host="$PWD/apps/macos/build/Build/Products/Debug/YtivHost" &&
node extensions/chrome/scripts/host.js install "$host" "$profile" &&
open apps/macos/build/Build/Products/Debug/Ytiv.app
open -na "Google Chrome" --args --user-data-dir="$profile" --no-first-run
```

1. 在新窗口访问 `chrome://extensions`，开启开发者模式，选择「加载已解压的扩展程序」，选中仓库下的 `extensions/chrome/dist/`。
2. 确认扩展 ID 是 `kkjebfhpdhgdkgkfkbekpjmmgdfheonn`。从工具栏打开 Ytiv 扩展，成功时显示「已连接到 Ytiv」。
3. 退出 Ytiv 后点击「重新检查」，确认提示启动客户端。重新打开应用后再试。若仍失败，检查当前浏览器的数据目录以及注册时的宿主路径是否与构建产物一致。

使用 Chrome for Testing 时，也可将上面的 Chrome 启动命令替换为下列命令。先把 `CHROME_FOR_TESTING` 设为浏览器可执行文件的绝对路径。

```sh
"$CHROME_FOR_TESTING" --user-data-dir="$profile" --no-first-run \
  --load-extension="$PWD/extensions/chrome/dist" \
  chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/popup.html
```

### 清理

在临时配置的扩展管理页移除 Ytiv，退出该测试浏览器实例和 Ytiv。回到原终端移除本次注册。脚本拒绝覆盖已有文件，也拒绝删除与本次安装内容不同的文件。

```sh
node extensions/chrome/scripts/host.js remove "${host:?}" "${profile:?}"
test ! -e "$profile/NativeMessagingHosts/local.ytiv.mac.json"
printf '本次临时配置目录 %s\n' "$profile"
git status --short
```

核对路径后可在 Finder 删除本次临时配置目录。如需撤销日历访问，请使用系统设置。构建产物和依赖缓存均由 Git 忽略。

## 开发流程

功能开发采用 TDD。每次选一个行为，先写测试并运行，确认失败原因后完成最小实现，再复跑用例和相关回归测试。
