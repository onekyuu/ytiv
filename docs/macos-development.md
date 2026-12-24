# macOS 开发说明

以下命令均从仓库根目录执行。客户端架构和云端日历配置见 [macOS 客户端](../apps/macos/README.md)，网站规则和通信协议见 [Chrome 扩展](../extensions/chrome/README.md)。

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

先退出其他 Ytiv 实例，避免占用本机通信端口。常规测试不会请求真实日历权限。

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

先准备好 [Chrome for Testing](../extensions/chrome/README.md#测试)，退出其他 Ytiv 实例。选一个名称唯一的专用测试日历，在未来七天内安排两段非全天日程，中间留出休息时间。运行期间保持桌面解锁，避免操作测试窗口。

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

## 构建与验证 DMG

在仓库根目录执行以下命令。打包需要 Xcode、Node.js、npm 和签名机钥匙串中与 [signing.sha1](../apps/macos/scripts/signing.sha1) 匹配的证书及私钥。指纹是 `codesign` 选择身份的公开标识。自签名证书可能不会出现在仅显示可信身份的列表中，可用 `security find-identity -p codesigning` 核对。无需把证书设为系统信任根。脚本编译并测试扩展，干净构建 Release，验证主程序和宿主架构、签名、版本及扩展资源，再生成并挂载校验只读 DMG。

```sh
bash apps/macos/scripts/package.sh
```

产物位于 `apps/macos/build/distribution/`，包括 `Ytiv-<版本>.dmg` 和对应的 `.sha256`。默认版本取自 `apps/macos/project.yml`，分发版本由[发布流程](release.md#标签和版本)注入。升级验收时对两份已挂载的应用分别用 `codesign -d -r-` 查看身份要求，用 `codesign --verify --strict -R` 交叉验证。首次从临时签名版升级可能再次请求授权。

退出正在运行的 Ytiv，按[扩展测试说明](../extensions/chrome/README.md#测试)准备 Chrome for Testing。以下命令把镜像中的应用装入临时用户目录，验证首启、替换、修复、配置保留和真实宿主连接。

```sh
npm --prefix extensions/chrome run test:distribution
```

## 开发流程

功能开发采用 TDD。每次选一个行为，先写测试并运行，确认失败原因后完成最小实现，再复跑用例和相关回归测试。
