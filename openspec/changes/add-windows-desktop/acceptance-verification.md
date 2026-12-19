# 第 8 组验证记录

验收基线为 `868be4c`，开发机为 Windows 11 x64，内测包为 0.3.0-beta.1。仅记录合成数据及版本。下列局部证据不替代真实环境验收，未满足整项条件的继续保留。

## 8.1 · 待验收

Windows 11 x64 10.0.22621，安装器未签名。用 Get-FileHash 与 .sha256 比对一致，SHA256 为 `2BF4EF8CD8BB8B8A3A57465FE0E7869EB148945A6D758DFEAB8A7CA752CB4B51`。apps/windows 下运行 `dotnet test tests/Ytiv.Offline.Tests --filter "StartupTests|SettingsTests|SessionTests"` 通过 18/18。已用托盘、引导和配置交互测试复核部分 D01、W01–W04 与 W09。未在干净标准账号安装发布包，未操作系统登录、锁屏、睡眠和改时。

## 8.2 · 待验收

Windows 离线运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter "ProviderTests|CloudTests|CredentialTests"` 通过 36/36，复用 Google、Outlook、Notion 合成响应检查授权边界、实例、来源切换、重启与撤权。缺少独立测试账号及 OAuth 客户端，未向真实账号发起请求，W05–W07、W12、W13 和第二阶段 8.2–8.5 均保留真实验收。

## 8.3 · 待验收

在 apps/windows 设 `YTIV_DURATION_TESTS=1` 后运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter SystemClockGrantAndEarlyEnd`。系统中断时钟实耗 4 分 31 秒，30 秒许可生效、默认 3 分钟到期、60 秒后手动确认通过。调用桌面会话入口，未模拟用户持续按键。`ApplicationTests|ForegroundTests` 7/7，显式交互 `WindowTests|ReleaseTests|AccessibilityTests` 12/12。专用 EditorWindow 真实最小化和恢复保留文字，W08 复用 overlap。未在专用账号执行真实桌面前台切换、打包应用升级或系统认证操作。

## 8.4 · 待验收

在 extensions/chrome 使用 Playwright Core 1.64.0 配套 Chrome for Testing 156.0.8078.4，设置 `YTIV_TEST_PORT=1` 并运行 `node --test --test-timeout=30000 tests/chrome.integration.js`。首次 Windows 清理遇到 EBUSY，显式先关上下文再清理，复跑 9/9。临时扩展副本只替换 Native Messaging 端口，真实 worker、标签页、视频、多窗口、无痕、第二配置、断线、离线截止及手动返回均通过。Windows 端另跑 `HostTests|BrowserTests|DistributionTests` 通过 12/12，验证二进制帧、真实本地管道、隔离注册及回退。没有在当前用户注册宿主。仍缺真实浏览器到宿主全链路、安装生命周期与 Mac 回归。

## 8.5 · 待验收

`dotnet test tests/Ytiv.Offline.Tests --no-restore --filter TwoIsolatedDevicesWithTheSameCalendar` 运行两个隔离的 Windows 会话，分别读取同一 google.json。相同时段命中同一模式，名单不同，单端临时许可和提前结束不影响另一端。回放通过 1/1。缺少 Mac 和另一台真实测试设备及同一日程的只读账号，不能替代两机验收。

## 最终回归与复查

- 在 apps/windows 运行 `dotnet restore`、`dotnet build --no-restore` 和 `dotnet test --no-build`。构建 0 警告、0 错误，规则 32 项、离线 81 项通过。时长用例和 27 个交互用例按需启用，均已单独执行。
- 显式交互全量首次复查有 1 项在 ReleaseTests.WithSession 初始化 MainWindow 时出现 WPF XAML 类型缓存 KeyNotFoundException。交互程序集内各套件共用桌面、焦点和缓存，改为串行执行。设置 `YTIV_INTERACTIVE_TESTS=1`，连续四轮 `dotnet test tests/Ytiv.Interactive.Tests --no-build` 均为 27/27。
- 对照 69a4622 之后的各组差异核对入口。系统窗口操作归桌面端，状态和许可由同一调度器提供。宿主与桌面共享帧和管道代码。扩展在探测与同步中读取相同平台选择，端口替身仅进入测试目录。打包仅使用两个发布项目与扩展白名单资源。第 8 组没有更改安装包内的应用实现。
