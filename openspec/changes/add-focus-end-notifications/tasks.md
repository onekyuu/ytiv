# Tasks

## 1. 调度和提醒

- [x] 1.1 先用共享时间线测试自然结束与连续切换，再接入 Mac 调度并验证重复刷新、延长、取消、回拨、唤醒及失效。
- [x] 1.2 先测偏好保存、内容与拒绝通知，再接入 Mac 系统通知、声音、设置和测试入口。
- [ ] 1.3 用相同样例先测 Windows 规则，再接入桌面调度及偏好，验证托盘通知和声音。
- [x] 1.4 用可控时钟复现 macOS 的 CalDAV 刷新失败跨过结束时间，验证提醒和撒花各触发一次，再修复失败时的到期判定，回归延迟、失效和去重场景。

## 2. 回归与验收

- [x] 2.1 回归 Mac 调度、规则和构建，更新设备使用说明。
- [ ] 2.2 两端实机授权、拒绝、横幅、提示音、睡眠和连续切换验收。

## 验证记录

Mac 测试入口为仓库根目录的 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build test`。单组追加 `-only-testing:YtivTests/FocusReminderTests`。使用隔离配置、替代通知发送器和合成日程。

| 任务 | 测试及首次失败 | 实现后复跑 |
| --- | --- | --- |
| 1.1 | `testSharedReminderTimeline` 结束、同模式、异模式及五分钟唤醒均没有提醒。随后 `testEditedDeadlineAndClockRollbackNotifyOnce` 在回拨时发两次，`testCloudLeaseExpiredBeforeEndDuringSleep` 在数据先失效时误报 | 修正后与 `testCancelledRevokedAndEarlyFinishStaySilent`、FocusMonitorTests、CalendarRefreshTests 共 28 项通过 |
| 1.2 | `testNotificationPreferencesAndContent` 未产生通知，`testNotificationDenialAndDeliveryFailure` 未提供错误提示 | 接入本机偏好和通知中心后 FocusReminderTests 6 项通过，含静音、关闭切换、总开关、测试入口和拒绝提示 |
| 1.3 | Windows 的 `SharedReminderTimeline` 初次缺少结束提醒，`LegacyPreferencesAndSilentToast` 未生成通知，`WakeOnlyReportsEndsCoveredByLastSnapshot` 未按缓存期限区分唤醒前的结束并误激活过期日程 | 传递快照单调截止时间，回归三个期限边界、偏好兼容、XML 转义及 `EditsCancellationAndRollbackDoNotDuplicateCompletion`，共 6 项通过。尚未实机验证托盘和声音 |
| 2.1 | `xcrun swift test --package-path packages/FocusCore`、上述 Xcode 全组、`xcrun swift-format lint --strict` 检查本次 Swift 文件 | 规则库 34 项通过，Mac 130 项中通过 128 项，跳过 LiveCalendarTests 的两个真实日历用例。格式检查通过。Release 通用构建通过 |

### 1.4 macOS 刷新跨过结束时间

使用上述 Mac 测试命令，将构建目录改为隔离临时目录，追加 `-only-testing:YtivTests/CalendarRefreshTests/testCalDAVFailureAcrossEndPreservesReminderAndCelebration`。第 60.5 秒发起请求，第 61 秒日程到期，下一次计时检查前返回失败。首次运行时 HTTP 503、超时、响应不完整均漏掉提醒和撒花，延迟六秒的限流响应也漏掉提醒，共 7 处断言失败。

修复后同一用例的六个场景通过。可重试且缓存仍可信时沿用到期判定，未启动缓存中的后续日程。超过五秒不撒花，授权失效和资源丢失均不提醒。去掉测试筛选，设置 `TEST_RUNNER_YTIV_CONFETTI_TEST=1`，全组 143 项中 141 项通过，2 项 LiveCalendarTests 未配置专用日历而跳过。

另在临时副本重放三种轮询时序，每种十次，30 次均收到带声音的模拟通知请求。模拟 503 跨过结束时间，接入 AppRuntime 的撒花回调后，验证了透明画布实际绘制和面板自动关闭。未向日常通知中心投递或连接真实 CalDAV 账号。

### Windows 验证环境

在 apps/windows 用临时 .NET 10.0.405 执行 `dotnet build -p:EnableWindowsTargeting=true -m:1`，零警告和错误。`dotnet test tests/Ytiv.Core.Tests --no-build` 通过 32 项。按安装脚本参数执行 `dotnet publish Ytiv.Desktop -r win-x64 -c Release --self-contained true -p:EnableWindowsTargeting=true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None`，得到单个桌面可执行文件。

本机无 WindowsDesktop 运行时。仅在临时构建副本的 runtimeconfig 中保留 Microsoft.NETCore.App，未修改测试程序集。用 `dotnet vstest Ytiv.Offline.Tests.dll --TestCaseFilter:FullyQualifiedName~ReminderTests` 运行提醒用例。连同非系统时钟的 SessionTests 和可移植的设置回归共 16 项通过。扩大范围时另有两个既有用例在 Mac 上失败。FailedReplacementPreservesOriginalAndCleansTempFile 收到 macOS 不同的文件替换异常，RecoveryRequiresExplicitChoiceAndArchivesOriginal 依赖 Windows 的 QueryInterruptTime。保留原断言，需在 Windows 执行 `dotnet test --no-build`。

两端实际通知授权、横幅、声音、系统睡眠和 Windows 安装仍待验证。没有关闭正在运行的正式客户端，也没有向日常通知中心投递测试消息。
