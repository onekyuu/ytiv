# Ytiv

Ytiv 取自 **Your Time Is Valuable** 的首字母，意为「你的时间很宝贵」。

Ytiv 是一款为个人使用设计的专注工具。你在选定的日历中安排时间，在 Ytiv 中配置专注模式。比如给一段日程加上 `#jp` 标签，到点后只允许使用 Obsidian、mpz、mpv 和 Chrome 中的 ChatGPT，日程结束后解除限制。

**当前源码支持选择 Apple、Google Calendar、Outlook 或 Notion 数据库作为日程来源。** 开启日历联动后，客户端按当前模式限制 Mac 前台应用。网站限制需要手动加载[随包提供的 Chrome 扩展](extensions/chrome/README.md)。

## Windows 11 x64 内测

[Windows 安装与卸载](docs/windows-installation.md) · [桌面入门](docs/windows-desktop.md) · [验收进度](openspec/changes/add-windows-desktop/tasks.md)

Windows 可独立运行，支持 Google Calendar、Outlook 与 Notion 数据库定时页面。应用名单、许可与日程连接保存在本机。Chrome 网站限制需单独启用集成。内测包未签名，真实环境联调仍有待验项。

## macOS 朋友试用

支持 macOS 14 及以上的 Apple 芯片和 Intel Mac。打开 DMG，将 Ytiv 拖入「应用程序」，推出磁盘映像后再启动。接收者无需安装 Xcode、Node.js 或运行终端命令。

这是本地 Ad Hoc 签名的内测版，未经过 Apple 公证。请先确认来源和校验值。macOS 可能阻止首次启动，按 [Apple 安全打开应用说明](https://support.apple.com/zh-cn/102445)处理，无需关闭系统安全保护。

打开「设置与连接」，按需开启日历联动。正式版从「应用程序」启动后自动注册本机宿主，导出扩展文件。要使用网站限制，点「安装与修复 Chrome 扩展」，按引导加载扩展。要限制整个 Chrome，直接在模式的应用规则中配置即可。

更新时先退出 Ytiv，覆盖旧应用，启动新版后按提示重新加载扩展。卸载前先在「选择日历来源」逐个断开不再使用的云端连接，在 Chrome 移除扩展，关闭登录启动，在 Ytiv 的「安装与修复 Chrome 扩展」中选择「移除集成」，再退出并移除应用。个人专注模式会保留。详见[镜像内的安装说明](apps/macos/scripts/安装说明.txt)。

## 配置一个专注模式

1. 打开 Ytiv，按 ⌘N 新建模式。输入「日语面试」，在「触发条件 → 所属日历 → 选择日历」中勾选已有的「日语学习」，点「完成」。可多选，也可手动输入其他日历名称或填写日程标签 `#jp`。
2. 将应用限制设为白名单，从「添加应用」中多选 Obsidian、mpz、mpv 和 Google Chrome。网站限制单独设为白名单，填写 `chatgpt.com`。域名默认包含子域名，请省略协议、端口和路径。
3. 保存后在侧栏选择模式查看详情。复制得到的副本默认停用，修改副本不影响原模式。

模式编辑器从当前来源取得日历名称。列表按名称匹配，当前来源内的同名日历会一起生效。手动输入的多个名称用逗号分隔，名称本身含逗号时请从列表中勾选。编辑旧模式时可以取消勾选或点名称旁的减号移除。日历和标签都可留空，选择日历不会自动开启日历联动。

模式和顺序存储在 `~/Library/Application Support/Ytiv/settings.json`。读取失败时保留原文件，先备份并检查文件再重新载入。

## 开启日历联动

1. 打开侧栏「设置与连接」（⌘,），点「选择日历来源」。默认 Apple 日历需要 macOS 日历完全访问权限，Ytiv 仅读取日程。Google 和 Outlook 需要配置客户端 ID 后构建，Notion 需要只读内部连接和已共享的数据库。详见[云端日历配置和操作](apps/macos/README.md#云端日历开发配置)。选择后开启自动专注，默认关闭。每次只使用当前来源，其他来源的授权和选择会保留。标题和备注在本机匹配，不发送给 Chrome。
2. 在所选来源创建带有 `#jp` 的定时日程，或使用模式配置的日历名称。日程开始后，菜单栏显示剩余时间。关闭主窗口仍会继续调度，点击菜单栏可重新打开「当前状态」。使用 ⌘Q 退出客户端会停止调度。
3. 在「设置与连接」中按需启用「登录时启动 Ytiv」。若显示需要批准，前往 macOS 登录项设置确认。Chrome 区域显示本机通信、扩展同步和无痕授权状态。每个配置文件都要单独检查。

同一时间只选一个模式。系统唤醒和时区变化会触发重算。Apple 日历变更通过系统通知更新，云端改动在下次读取成功后生效。修改本次模式的名单将在下次专注生效。规则快照仅在进程内保留，重新启动后按已保存的配置判断。

### 切换来源和恢复连接

- 选中一个来源并确认后，Ytiv 会立即撤下旧日程的应用限制，在下次 Chrome 同步时更新网站规则。新来源读取完成前保持空闲。取消、授权失败或保存失败时仍使用原来源。切回已连接的来源，点「使用已保存的选择」即可复用有效授权。授权失效时按提示重新连接。
- 已连接的 Google 和 Outlook 可以点「修改日历选择」，Notion 可以点「修改日期和备注列」。名称变化时请检查旧模式中的日历名，Ytiv 不会自动改写规则。关闭自动专注保留全部连接。主动断开仅删除指定连接的本机授权和选择，断开当前来源同时关闭自动专注。
- 正常每五分钟读取当前至未来七天的云端日程。已知日程按本机时钟切换。「设置与连接」显示最近成功时间，支持立即刷新。请求失败后会等待再试，限流时需遵守服务端等待时间，手动刷新也不会跳过等待。
- 断网期间不会从失效结果新开专注。当前限制最多保留到原结束或上次成功读取后十分钟中较早的时刻。例如 09:00 刷新成功，09:05 断网，原本到 10:00 的限制最迟于 09:10 解除。撤权或完整刷新后日程为空时立即解除，不会自动改用 Apple 日历。

### 升级和回退

第一次升级会将原 Apple 日历开关迁移到 `~/Library/Application Support/Ytiv/calendar-source.json`，保留原模式。没有云端配置时仍可直接使用 Apple 日历和设置页的「单个日历只读检查」。选中云端后不再请求 Apple 权限。来源配置损坏时保留文件并暂停自动专注，请退出应用，检查或恢复该文件后再启动。

旧版只读 Apple 日历及旧开关。回退前先退出 Ytiv 并备份配置，若希望避免旧版恢复先前的 Apple 限制，可先执行 `defaults write local.ytiv.mac calendarScheduling -bool false`。启动旧版后在设置中核对 Apple 联动状态。重新升级时以新版本的来源配置为准。

## Mac 应用拦截

专注开始、切换模式、切换前台应用或临时许可到期时，Ytiv 会检查当前前台应用。受限时尝试隐藏该应用并打开「当前状态」，显示应用名、限制原因和本段专注的结束时间。Ytiv 不会强制退出应用，后台音频和任务仍可能继续运行。

- 选择「继续专注」可关闭提示。也可选择「临时放行此应用」，直接为本次被拦截的应用申请许可。放行成功后，Ytiv 会尝试切回原进程。到期时如果仍在使用该应用，Ytiv 会重新拦截。
- 拦截范围是具有应用标识的常规前台应用。Ytiv、系统设置、输入法、系统认证与授权服务保留可用。后台进程和菜单栏辅助应用不在这一范围内。
- macOS 可能短暂显示目标窗口或拒绝隐藏请求。系统恢复前台窗口也需要时间。这项功能适用于自我管理，退出 Ytiv 后拦截停止。

## Chrome 网站拦截

- 先通过应用规则允许 Google Chrome，再配置网站名单。专注开始、模式变化或放行到期时，扩展检查所有已授权窗口中的前后台标签。顶层 HTTP 和 HTTPS 网页命中限制后在原标签页打开本地拦截页。允许页面中的图片、脚本和嵌入内容不单独拦截。
- 重定向会停止原页面的播放，未提交的内容、滚动位置和播放进度可能丢失。扩展响应导航时网页可能短暂显示。拦截页可以向 Ytiv 申请放行当前主机名。获准或专注结束后，点击「返回原网站」才会加载原网址。关闭的标签不重开。
- 网站限制生效且 Chrome 正在运行、应用规则允许时，连续超过 10 秒未收到同步会临时限制 Chrome。可从拦截提示查看修复步骤或临时放行 Chrome。重连自动恢复当前规则。Mac 客户端退出后，当前浏览器会话内的扩展仍按最近收到的截止时间解除限制。
- 只有已安装、已启用扩展的配置文件受保护。若要覆盖无痕窗口，请打开 `chrome://extensions` → Ytiv → 详情 → 在无痕模式下启用。未授权无痕窗口不会单独触发整浏览器拦截。

## 临时放行与提前结束

- 在「设置与连接」里选择全局放行时长，默认 3 分钟。可选 1、3、5、10 分钟或自定义正整数分钟，点「完成」保存。已有许可的截止时间不随设置变化。
- 专注期间从菜单栏打开「当前状态 → 临时放行」，选择一个受限应用或填写受限网站的域名。填写非空理由并连续按住按钮 30 秒。松开、取消或切离窗口会清零，按满自动生效。网站许可只对应输入的主机名，不放行其他子域或整个浏览器。
- 在「当前状态 → 提前结束」填写理由并提交。等待 60 秒后仍需手动确认，也可取消。确认后只跳过本次日程，其他仍在进行的日程可立即接替。不会修改 Apple 日历或后续重复日程。
- 理由只用于当次交互，不写入配置或日志。临时许可和跳过记录只保留在当前进程内，切换模式或日程会清除旧的许可。退出后重新启动会重新匹配日程。

## 第一版范围

- 根据日程标签或所属日历自动选择一个专注模式，标签优先。
- 独立配置应用和网站的黑白名单。Mac 客户端拦截受限前台应用，Chrome 扩展将受限标签页重定向到本地拦截页。
- 填写理由并连续长按 30 秒后，临时放行单个目标。默认放行 3 分钟。

第一版只在本机执行，暂不提供跨设备同步、使用统计或独立的番茄钟循环。

## 仓库导航

在 Windows 上接手第三阶段时，先看[跨设备交接](agent.md)和 [Windows 开发说明](docs/windows-development.md)。运行 `./apps/windows/installer/build.ps1` 生成 Windows 当前用户安装包和校验文件。

| 目录 | 职责 |
| --- | --- |
| [AGENTS.md](AGENTS.md) | 仓库协作约定、开发流程和测试边界 |
| [docs/PRD.md](docs/PRD.md) | 第一版产品需求和验收场景 |
| [openspec/changes](openspec/changes/) | 各阶段提案、设计、行为规格、任务和脱敏验收记录 |
| [apps/macos](apps/macos/README.md) | SwiftUI 客户端、Apple 与云端日历接入、应用拦截和本机通信宿主 |
| [packages/FocusCore](packages/FocusCore/README.md) | 可独立测试的日程匹配、名单和解锁规则 |
| [extensions/chrome](extensions/chrome/README.md) | TypeScript 和 Manifest V3 扩展、网站限制与拦截页 |
| [fixtures](fixtures/README.md) | 跨模块共用的域名、消息与日历样例 |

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

## 生成分享包

在仓库根目录执行以下命令。打包需要 Xcode、Node.js 和 npm。脚本编译并测试扩展，干净构建 Release，验证主程序和宿主架构、签名、版本及扩展资源，再生成并挂载校验只读 DMG。

```sh
bash apps/macos/scripts/package.sh
```

产物位于 `apps/macos/build/distribution/`，包括 `Ytiv-<版本>.dmg` 和对应的 `.sha256`。版本取自 `apps/macos/project.yml` 中的 `MARKETING_VERSION`，发布时同步调整 `extensions/chrome/manifest.json` 的版本，增加 `CURRENT_PROJECT_VERSION` 并重新生成 Xcode 工程。

退出正在运行的 Ytiv，按[扩展测试说明](extensions/chrome/README.md#测试)准备 Chrome for Testing。以下命令把镜像中的应用装入临时用户目录，验证首启、替换、修复、配置保留和真实宿主连接。

```sh
npm --prefix extensions/chrome run test:distribution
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

### 模式窗口与常驻测试

以下测试会启动客户端并操作前台窗口，使用独立临时配置和模拟日程。测试会关闭主窗口，等待日程开始，从菜单栏重新打开并核对生效名单。按系统提示允许 Xcode 执行界面测试，运行期间请勿操作测试窗口。

界面测试方案还会构建专用的 `YtivTestPad` 记事窗口。模拟日程只能对这个测试应用执行隐藏。测试会输入未保存的文字，验证再次打开、连续按住 31 秒、切回原窗口及 1 分钟放行到期。请为完整界面测试预留数分钟，并保持桌面解锁。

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

也可在「设置与连接 → 单个日历只读检查」中输入测试日历名称，点击「授权并检查」。只想检查一个日历时，请保持自动联动关闭。

### 两段日程联合回放

先准备好 [Chrome for Testing](extensions/chrome/README.md#测试)，退出其他 Ytiv 实例。选一个名称唯一的专用测试日历，在未来七天内安排两段非全天日程，中间留出休息时间。运行期间保持桌面解锁，避免操作测试窗口。

```sh
YTIV_TEST_CALENDAR=test npm --prefix extensions/chrome run test:calendar
```

该命令只读取指定日历。先用空配置创建「日语面试」，按两条真实日程的起止时刻检查应用和网站规则，再用临时配置、两段时长和休息时长驱动 Debug 版回放。回放将准备、第一段、休息和第二段各压缩或延展到 12 秒，验证菜单栏、YtivTestPad 窗口与隔离 Chrome 的跳转和手动返回。不会更改系统时钟或日历，也不会将日程标题、备注或事件标识写入回放文件。

默认从执行时刻开始查询。复跑短日程时，可同时设置 `YTIV_PAIR_START` 为上一次查询起点的 ISO 8601 时间（含时区）。找不到符合条件的两段时，联合命令会明确失败。日历测试、长按联调和客户端退出测试共用本机通信端口，请逐个运行。

### 可选的系统验收

在适合中断当前工作的时间执行。先记录原有日历授权和登录项状态，结束后按需恢复。

- **日程变更**　使用独立测试日历和匹配模式，缩短或延长一条进行中日程，核对剩余时间。取消日程后应回到空闲或恢复其他仍有效的模式。
- **睡眠唤醒**　分别在日程中途和结束后唤醒 Mac，确认只显示实际剩余时间，过期日程不会重新开始。
- **权限变化**　在系统设置的「隐私与安全性 → 日历」中撤销权限，确认状态变为空闲并提示重新授权。恢复权限后检查当前日程是否重新匹配。若系统要求重新打开应用，按提示操作。
- **登录启动**　从固定位置启动已签名的应用，开启登录启动并批准，重新登录后确认菜单栏和日程状态。关闭开关后再次登录，确认系统没有自动启动 Ytiv。验收时关闭 macOS 的重新打开窗口选项，避免混淆两种启动方式。

### 使用独立 Chrome 配置验证连接

在同一个终端中依次执行以下步骤。宿主和注册文件只写入新建的临时浏览器数据目录。请先构建项目。若仓库位于外置磁盘，建议从本机磁盘运行宿主，以免启动延迟。

```sh
profile="$(mktemp -d)" &&
host="$profile/YtivHost" &&
cp apps/macos/build/Build/Products/Debug/YtivHost "$host" &&
node extensions/chrome/scripts/host.js install "$host" "$profile" &&
open apps/macos/build/Build/Products/Debug/Ytiv.app
open -na "Google Chrome" --args --user-data-dir="$profile" --no-first-run
```

1. 在新窗口访问 `chrome://extensions`，开启开发者模式，选择「加载未打包的扩展程序」，选中仓库下的 `extensions/chrome/dist/`。
2. 确认扩展 ID 是 `kkjebfhpdhgdkgkfkbekpjmmgdfheonn`。从工具栏打开 Ytiv 扩展，同步成功时弹窗显示「已连接到 Ytiv」。Mac 端「设置与连接」同时显示绿色「已连接」和最近同步时间，超过 10 秒没有新同步则显示「已断开」。首次启用后请按弹窗说明检查无痕授权。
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
