# 第 3 组桌面验证记录

Windows 11 x64（22621）、.NET SDK 10.0.405。在 `apps/windows` 运行以下命令，筛选值用下文的测试名或其唯一片段。首次更改项目引用时省略 `--no-restore`，红灯后移除筛选复跑同一项目。默认测试只用临时目录、合成事件和可控外部边界。交互开关仅在单独的 PowerShell 进程中设置。

```powershell
dotnet test tests/Ytiv.Offline.Tests --no-restore --filter <测试名> --logger "console;verbosity=normal"
$env:YTIV_INTERACTIVE_TESTS = "1"
dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter <测试名> --logger "console;verbosity=normal"
```

## 3.1 版本化配置

- `RestartRestoresOrderedProfilesAndPreferences` 首次重启读到空列表，加入序列化后顺序、启停、两种名单、时长与联动开关均还原，8 项通过。
- `FailedReplacementPreservesOriginalAndCleansTempFile` 首次备份路径受阻仍直接覆盖。改为同目录临时文件、刷盘重读、原子替换后，故障下原件字节不变且无临时残留，成功时可取回备份，9 项通过。
- `InvalidVersionOrContentCannotReplaceSettings` 首次写入未知版本未被拒绝。校验版本、模式、唯一标识和时长后 10 项通过。

## 3.2 损坏文件

- `DamagedSettingsStartIdleAndBlockOverwrites` 首次构造抛出 JSON 异常。改为提示恢复、关闭联动且模式为空，阻止普通覆盖后离线 11 项通过。
- `RecoveryRequiresExplicitChoiceAndArchivesOriginal` 首次恢复后仍处在错误状态，改为从备份或空配置显式恢复并将原件另存为 .damaged，离线 12 项通过。
- `CorruptFileShowsRecoveryBeforeEditing` 首次窗口无恢复入口。显示错误和两个恢复操作、禁用正常编辑，恢复后可以操作，显式交互 2 项通过。

## 3.3 模式管理

每次从 WPF 控件入口新增一个测试。首次均未找到对应入口，逐项加入后复跑整个显式交互项目。用专用窗口和独立临时配置，写入后重新读取核对结果。

| 测试 | 首次缺少的操作 | 通过数 |
| --- | --- | --- |
| CreateProfilePersistsSelection | 模式列表和新建 | 3 |
| DuplicateIsDisabledWithANewIdentity | 默认停用的独立副本 | 4 |
| EditCopyDoesNotRewriteOriginal | 编辑名称、条件、应用与网站策略 | 5 |
| TogglePersistsAfterReload | 启停 | 6 |
| DragChangesPriorityAcrossRestart | 拖动手柄和键盘排序，发送 WPF 拖动完成事件后核对顺序 | 7 |
| DeleteOnlySelectedProfileAfterConfirmation | 二次确认删除 | 8 |
| GeneralPreferencesSurviveRestart | 放行分钟数和联动开关 | 9 |

应用名单本组使用合成标识，实际应用发现与选择在第 5 组。

## 3.4 常驻与状态

- `BackgroundTickAdvancesAdjacentSharedEvents` 首次推进到开始仍空闲。利用共享 adjacent 输入和可控时钟重算，关掉联动清除日程，离线 13 项通过。
- `CloseToTrayStillUpdatesAndReopensSummary` 首次通知区域无模式与剩余时间。接入 NotifyIcon、定时重算和隐藏窗口，验证关窗后切换至学习、剩余 02:00、重开显示合成标题与名单，交互 10 项通过。通过托盘对象的打开入口调用，未模拟系统托盘点击。

## 3.5 单实例

- `SecondLaunchSignalsPrimaryAndExitAllowsRestart` 首次第二个入口仍报告主实例。以当前用户及会话限定具名互斥量和自动复位事件，次实例仅通知主窗口，退出释放注册与句柄。独立随机名称下实测第二次进入触发一次信号，释放后可重新成为主实例，离线 14 项通过。此项以同进程两个入口验证 Windows 内核对象，双进程发布包复验归 8.1。

## 3.6 登录启动

- `LoginIsOptInAndQuotesSpacedPath` 初次未能启用。使用带引号的绝对 EXE 路径及 --background 后启用和移除成功，离线 15 项通过。
- `DeniedOrDisabledLoginDoesNotReportSuccess` 首次写入拒绝抛出异常，处理异常并检查系统禁用状态后 16 项通过。
- `OversizedOrUnownedEntryIsNeverWritten` 首次接受超长路径，限制长度、拒绝替换或删除未知同名条目，17 项通过。
- `LoginControlDefaultsOffWithoutRegistryAccess` 首次缺少开关。WPF 入口注入登录控制器，测试未注入时禁用，交互 11 项通过。生产入口接入当前用户 Run 和只读 StartupApproved 检查，后台启动默认不显示窗口。仅用隔离替身验证，未写用户注册表或真实注销登录。

## 3.7 系统事件与时间

- `KnownBoundariesApplyBeforeResumeRefresh` 首次只有刷新请求。挂起、锁屏先本地重算，恢复与解锁在已知边界生效后才通知刷新，离线 18 项通过。
- `ClockAndZoneChangesReevaluateBeforeRefresh` 首次没有改时、时区的刷新通知，补齐后 19 项通过。接入 SystemEvents、UTC 和 QueryInterruptTime，退出退订。
- 测试经公开系统事件入口和可控时钟推进，未实际修改用户系统时间、锁屏或睡眠。刷新只提供事件入口，真实网络读取归第 4 组，真实睡眠验收归 8.1。

## 3.8 长按和中断

- `CompletedHoldUsesConfiguredMinutesAndExpiresDuringSleep` 首次 30 秒不产生许可。接入配置时长和独立计时，完成后 1 分钟跨睡眠过期，离线 20 项通过。
- `InterruptedHoldNeverCompletesOnWake` 首次锁屏、挂起和只收到恢复事件时均误放行。先取消再重算，三项回归通过，离线 23 项通过。
- 3.7 补验：首次接入实时时钟后，7 个 WPF 用例因 kernel32 缺少入口失败。`WindowsInterruptTimeIsAvailableAndMonotonic` 单独复现。核对本机导出，改用 api-ms-win-core-realtime-l1-1-1.dll 后离线 24 项和交互回归通过。环境异常未计作长按行为的首次失败。
- `KeyboardReleaseResetsProgressAndContinuousHoldGrants` 首次没有专用解除窗口，加入空格键按下、松开和失焦取消，交互 12 项通过。
- `PointerCaptureLossCancelsRequest` 首次鼠标按下没有申请，接入捕获与中断，实际释放捕获后无许可，交互 13 项通过。
- `StatusOpensSpecificBlockedTarget` 首次缺少目标输入，接入状态页与专用放行窗口，按准确标识办理，锁屏事件清除等待，交互 14 项通过。使用 WPF 路由事件与可控时间，真实应用拦截归第 5 组，真实长按归 8.3。

- 补验 `BackgroundLaunchCanOpenReleaseBeforeFirstShow`。后台启动后首次申请放行时，WPF 拒绝将未显示的主窗口设为所有者。先打开状态窗口再设置所有者，显式交互 20 项通过。

## 3.9 提前结束界面

- `EndButtonWaitsForSixtySecondsAndExplicitClick` 首次缺少入口。加入理由、等待与确认操作，59 秒时按钮禁用，60 秒仅启用按钮，点击后才跳过。检查合成理由不出现在配置和备份中，交互 15 项通过。
- `CancelOrSessionSwitchInvalidatesConfirmation` 回归验证取消后仍执行原实例，切换后旧窗口关闭且不能跳过新实例，交互 16 项通过。

## 3.10 桌面入门和键盘检查

已编写[桌面入门](../../../docs/windows-desktop.md)，并同步[开发说明](../../../docs/windows-development.md)。本项按交互和文档检查验收。

- `KeyboardEditingAtBothScales` 以空格键事件触发新建与保存，重读验证模式名。
- `KeyboardReleaseAtBothScales` 打开放行窗口、以连续空格键和可控时钟完成放行，检查到期收回，再复验提前结束等待与取消。
- `KeyboardTrayOpenAndExit` 将 Enter 消息交给测试托盘菜单，验证关窗隐藏后可重开，退出菜单项触发退出回调。
- 测试向专用窗口发送 WM_DPICHANGED 并断言 WPF 实际返回 96、144 DPI（100%、150%）。使用窗口按键事件和菜单消息，不更改系统缩放，不操作其他窗口。未核对真实任务栏找图标、系统级 Tab 导航、多显示器或注销登录。

最终运行 `dotnet restore`、`dotnet build --no-restore`，7 个项目 0 警告、0 错误。`dotnet test --no-build` 通过 31 个规则和 24 个离线用例，按设计跳过 20 个交互用例。独立设置开关后 `dotnet test tests/Ytiv.Interactive.Tests --no-build --logger "console;verbosity=normal"` 20/20 通过。未执行真实账号和发布包联合验收。
