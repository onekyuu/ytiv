# Tasks

实施时每次只推进一项。先从公开入口执行合成用例，确认因缺少行为而失败，再做最小实现并复跑。按项记录用例名、命令、首次失败原因和通过结果。没有设备或权限时保持对应验收未勾选。

## 1. 时间与选择

- [x] 1.1 在共享样例中给出独立预期，先测立即、预约、跨日、取消、非法时长和重复提交，再实现两端本机一次性安排（M01–M03）。
- [x] 1.2 用可控时钟先测创建后新增或改期造成的起点冲突、中途接管、完全覆盖、同模式相邻实例和固定截止，再在 Swift 与 .NET 调度入口实现日历优先（M04–M05）。
- [x] 1.3 先测改期、取消、跳过、未匹配、失权和离线到期，区分日历清理与本机安排，验证不会从过期结果启动日历专注（M06–M07）。
- [x] 1.4 在两端创建入口用可控时钟先测日历专注期间立即开始、预约未来和跨开始边界提交均被拒绝，再实现提交时复核。验证临时放行不绕过限制、连续日程之间不开放入口、拒绝后不自动补建（M10–M11）。
- [x] 1.5 用共享样例先测立即开始与预约的部分重叠、包含、同一时段、相邻边界及普通日程，再在两端提交入口复用日历匹配规则检查完整时段。验证提交前新增的冲突会被拒绝，调整时间后可重试（M12–M14）。

## 2. 桌面执行

- [x] 2.1 先测 Mac 无权限和 Windows 关闭联动时的运行、切换及睡眠唤醒，再接入 FocusMonitor 与 DesktopSession，验证名单快照和通知（M01、M07–M09）。
- [x] 2.2 先测两端应用及浏览器限制、切换清理、临时放行和提前结束，核对日历接管前的扩展截止和断线解除（M04、M07–M08）。
- [x] 2.3 在 macOS 隔离配置先测入口禁用与恢复、填写期间日历变化、冲突提示与保留输入、调整后重试、开始与取消、等待空档提示和倒计时，再实现 SwiftUI 交互（M01–M05、M10–M14）。
- [ ] 2.4 在 Windows 隔离配置用相同场景先测 WPF 入口、输入和状态转换，再实现并核对键盘操作（M01–M05、M10–M14）。

## 3. 验收

- [x] 3.1 更新 PRD、三语 README 和使用说明，区分创建时拒绝已知冲突与创建后日历优先，写明固定结束、不顺延和退出行为。复跑 FocusCore、Windows Core 与 Offline、Mac 调度和扩展测试，执行严格校验。
- [x] 3.2 macOS 实机用专用测试应用及独立浏览器配置验收预约、日历抢占、恢复、提前结束和退出。
- [ ] 3.3 Windows 实机独立复验相同场景及托盘常驻。若 Edge 已接入，两个平台均补测双浏览器交接，记录脱敏结果。

## 本机验证记录

- 1.1–1.5　两端使用 [manual-focus.json](../../../fixtures/manual-focus.json)。先跑 `xcrun swift test --package-path packages/FocusCore --filter ManualFocusTests`、`dotnet test apps/windows/tests/Ytiv.Core.Tests --filter FullyQualifiedName~ManualFocusTests`。CreateAndCancel 最初无法保存有效预约，ConflictsAndLateCalendar 最初允许重叠时段。修复后通过。补测跨日、同模式、普通日程、相邻时段、完全覆盖、过期及停用模式。Mac 的 testManualSubmissionRechecksLatestCalendar 覆盖提交前日历变化和修改时长后重试。
- 2.1–2.2　Mac 与 Windows 的 ManualWorksWithoutCalendarAndSurvivesDisconnect 最初在日历关闭时没有生效。修复后，预约、断开、临时许可清理、提前结束和云端过期隔离通过。testManualYieldsToCalendarAndResumesWithoutGrant 与 LateCalendarClearsTheGrantAndResumesManualUntilItsOriginalEnd 使用可控时间验证手动、日历、手动三个阶段，Chrome 和 Edge 同步得到一致的截止时刻。
- 2.3　用 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -only-testing:YtivUITests/ProfileWindowTests/testManualWithoutCalendar -only-testing:YtivUITests/ProfileWindowTests/testReserveAndCancelManual test` 验证。最初找不到入口，随后修正表单按钮样式和空闲提示优先级。立即开始、预约与取消、设置、日历权限和扩展引导共 5 项通过。输入冲突复核另有调度入口测试。
- 3.2　专用测试应用 `-only-testing:YtivUITests/AppInterceptionTests/testManualPreservesDraftAndEndsAfterConfirmation` 通过。无日历时手动启动后，测试应用被切离且进程保持，等待 60 秒并确认结束后未保存文本仍在。双浏览器实测见 [Edge 验收记录](../add-edge-support/tasks.md)。日历接管和唤醒使用合成时间与本机调度测试，未操作个人日历。
- 3.1　`xcrun swift test --package-path packages/FocusCore` 39 项通过。上面的 Xcode 命令改用 Ytiv 方案并去掉筛选，137 项通过，2 项真实日历测试跳过。`dotnet build apps/windows/Ytiv.slnx -p:EnableWindowsTargeting=true` 交叉编译 0 警告、0 错误。分别对 Ytiv.Core.Tests 和 Ytiv.RuntimeSetup.Tests 运行 `dotnet test --no-build`，37 和 24 项通过。
- Mac 上用临时 net10.0 项目直接链接 DesktopSession、SettingsStore、日历模型、浏览器会话、注册管理和测试，使用现有可控时钟及内存注册表替身。`dotnet test <临时目录>/portable --filter 'FullyQualifiedName!~WindowsInterruptTime'` 通过 12 项。未筛选运行时 Windows 专属时钟因缺少系统 DLL 无法运行。未替换产品实现。
- 2.4、3.3　新增 WPF 用例 ManualWithoutCalendar，已编译。Windows 实机仍需运行 Offline 和 Interactive 测试并核对键盘输入、托盘、应用切离及日历抢占。
