# Windows 桌面改版验收记录

本次以 `35d759e` 为基线。Windows 11 x64，.NET SDK 10.0.405，Windows Desktop Runtime 10.0.16。对照当前 [SwiftUI 源码](../../../apps/macos/Ytiv)、[ProfileWindowTests](../../../apps/macos/YtivUITests/ProfileWindowTests.swift) 和 [AppInterceptionTests](../../../apps/macos/YtivUITests/AppInterceptionTests.swift)。下表只记录 Windows 执行结果与 Mac 源码对应位置。缺 Mac 设备，未执行 XCTest 或取得 Mac 运行图。

## UI01–UI20 对照

模式使用「面试练习」、合成日历、`#jp`、测试程序和 `example.org`。主窗口启动标题与 YtivApp 一致。Windows 用所属窗口承载弹窗，关闭后启用上层并请求将焦点还给原入口。保留系统标题栏操作、键盘修饰键、稳定应用标识、损坏配置恢复和显式返回原窗口。

| 场景 | Mac 对照 | Windows 入口、提交与返回 | 代表性验证 |
| --- | --- | --- | --- |
| UI01 | ProfileWindow | 默认当前状态，点侧栏模式直达只读详情，返回不改启停 | SidebarOpensReadOnlyDetails |
| UI02 | YtivApp | 关闭隐藏，托盘或单实例信号唤回状态。有草稿时先恢复所属窗口 | CloseToTrayStillUpdatesAndReopensSummary、ReopenWithDraftAndDeferredSite |
| UI03 | SetupGuide | 损坏配置优先恢复备份或空配置。首次引导可跳过，设置日历不自动申请权限，Chrome 入口直达引导 | RestoreBackupBeforeEditing、WelcomeOffersSetupWithoutAccess |
| UI04 | ProfileLibrary、ProfileWindow | 详情开关立即保存。工具栏和右键复制选中停用副本，拖动和键盘排序保持选择 | MenuCopiesItsOwnTarget、ReorderKeepsSelection、FailedToggleAndReorderKeepSelection |
| UI05 | ProfileWindow | 指名删除，取消保留。确认后回退至剩余模式或当前状态 | NamedDeletionCanBeCancelled |
| UI06 | ProfileEditor | 侧栏、空闲页或 Ctrl+N 打开空草稿，取消或关闭无文件变化。保存成功才选中新模式 | CancelCreationIsClean、CreateProfilePersistsSelection |
| UI07 | ProfileEditor | 编辑弹窗内启停随草稿保存，写入失败可重试。生效中的名单仍取快照 | EditFailureKeepsDraftAndSnapshot |
| UI08 | CalendarPicker、ProfileFields | 二级多选从已选资源缓存读取。完成回到草稿，按名称合并同名项，含逗号的原名保留。无来源仍能手填 | PickCalendarsByWholeName、NoCalendarSourceKeepsManualEntry |
| UI09 | ProfileFields | 添加应用多选后回到编辑器，按标识保存。图标不可读用占位，目录失败保留浏览与手填。Windows 系统文件对话框未人工点选 | InstalledPickerSeparatesIdentitiesAndShowsIcons、FailedCatalogKeepsManualAppEntry |
| UI10 | ProfileFields | 应用和网站各按不限制、白名单、黑名单排列。切换保留名单，非法或重复输入不提交 | BatchInputRejectsDuplicates、PolicySegmentsPreserveLists |
| UI11 | ScheduleSettings | 底部设置或 Ctrl+, 打开日历、Chrome、时长、提醒、启动。开关独立提交，无来源禁用联动 | SettingsOrderAndNoSource、ImmediateRemindersIgnoreDurationDraft、SidebarShortcutsAtMinimumSize |
| UI12 | ScheduleSettings | 预设或自定义正整数，完成才保存时长，关闭放弃时长，保留已提交偏好 | GeneralPreferencesSurviveRestart、ImmediateRemindersIgnoreDurationDraft |
| UI13 | CalendarSourceSetup | 设置 → 选择来源。取消回设置不切换，确认后才切换。合成 Google、Outlook 目录及 Notion 属性映射，切回复用原连接 | CalendarApplyCancelAndDisconnect、SourceMappingOnlyCommitsAfterExplicitSelection |
| UI14 | ScheduleSettings | 在设置刷新，二级窗确认断开所选来源。凭据被占用时返回设置重试，失败不擅自切源 | RetryCleanupWithoutActiveSource、RevokeReconnectAndDisconnectOnlyOne |
| UI15 | SetupGuide、ChromeConnectionStatus | 设置 → Chrome 安装与修复。分别显示注册、探测、同步和无痕状态。取消移除保留注册，确认后手动移除各配置扩展 | BrowserSettingsFollowLiveSync、ChromeRemovalRequiresConfirmation |
| UI16 | ProfileWindow | 空闲按状态给出创建或设置入口。专注时显示日程、模式、倒计时、结束时间、两项操作、许可及规则 | IdleExplainsCalendarSetup、CountdownAndGrantsUseSessionClock |
| UI17 | AppInterceptionTests | 顶部提示，继续仅收起。编辑时保留草稿，放行后主动返回。专用 TestPad 验证原生最小化恢复，拦截事件用合成窗口身份 | NativeMinimizeAndRestoreKeepDraft、InterceptionProtectsDraftAndDismissesOnce、LateMinimizeCannotFollowChangedProfile |
| UI18 | AccessSheet | 手动入口先开弹窗，默认网站，可改应用。定向请求锁定目标，过期请求失效 | ManualReleaseSelectsTargetInside、UnlockOnlyOpensPromptForCurrentExactHost |
| UI19 | AccessSheet | 鼠标或空格长按，中止清零，30 秒满自动放行。未写入理由 | KeyboardReleaseResetsProgressAndContinuousHoldGrants、PointerCaptureLossCancelsRequest |
| UI20 | EndSessionSheet | 非空理由提交后等待 60 秒，再手动确认。取消或切换令旧请求失效 | EndButtonWaitsForSixtySecondsAndExplicitClick、EndShowsEventAndReplacesRequest |

## UI21 和 UI22

[旧版窗口](screenshots/before.png)与下列新版图均来自启动后的 WPF 窗口。用 `RenderTargetBitmap` 仅截取测试窗口内容，不包含桌面、真实账号、令牌或解除理由。新版使用隔离配置和可控时钟，浅色为 96 DPI，深色为 144 DPI。按 [Windows 开发说明](../../../docs/windows-development.md#4-还原构建和测试) 可重新生成。

| 场景 | 浅色 | 深色 |
| --- | --- | --- |
| 首次引导 | [100%](screenshots/welcome-Light.png) | [150%](screenshots/welcome-Dark.png) |
| 空闲 | [100%](screenshots/idle-Light.png) | [150%](screenshots/idle-Dark.png) |
| 正在专注 | [100%](screenshots/focus-Light.png) | [150%](screenshots/focus-Dark.png) |
| 只读详情 | [100%](screenshots/detail-Light.png) | [150%](screenshots/detail-Dark.png) |
| 新建 | [100%](screenshots/create-Light.png) | [150%](screenshots/create-Dark.png) |
| 编辑 | [100%](screenshots/editor-Light.png) | [150%](screenshots/editor-Dark.png) |
| 应用和网站限制 | [100%](screenshots/rules-Light.png) | [150%](screenshots/rules-Dark.png) |
| 多选日历 | [100%](screenshots/calendars-Light.png) | [150%](screenshots/calendars-Dark.png) |
| 设置与连接 | [100%](screenshots/settings-Light.png) | [150%](screenshots/settings-Dark.png) |
| 时长和提醒 | [100%](screenshots/preferences-Light.png) | [150%](screenshots/preferences-Dark.png) |
| 日历来源 | [100%](screenshots/source-Light.png) | [150%](screenshots/source-Dark.png) |
| Chrome 安装与修复 | [100%](screenshots/chrome-Light.png) | [150%](screenshots/chrome-Dark.png) |
| 拦截 | [100%](screenshots/blocked-Light.png) | [150%](screenshots/blocked-Dark.png) |
| 临时放行 | [100%](screenshots/release-Light.png) | [150%](screenshots/release-Dark.png) |
| 提前结束 | [100%](screenshots/end-Light.png) | [150%](screenshots/end-Dark.png) |
| 最小窗口及长列表 | [100%](screenshots/minimum-Light.png) | [150%](screenshots/minimum-Dark.png) |

复查 840 × 570 与 620 × 440，长名称在详情换行、侧栏省略并提供悬停全文。50 项测试验证底部操作可见。根据截图调整深色强调文字、状态图标、弹窗内边距和长列表滚动条位置。弹窗纵向滚动，主操作置于固定区域。测试中切换资源字典，核对草稿、逻辑焦点和请求状态。高对比度使用完整基础主题及系统画刷，[示例](screenshots/contrast.png)取本机当前系统色。

当前桌面缩放为 175%。通过测试窗口的 WM_DPICHANGED 复验 96/144 DPI，未更改全局显示设置。未操作系统剪贴板或个人扩展目录，通知和登录使用替代发送器、内存启动项。未验证系统设置实际切换、讲述人朗读、物理键鼠全流程和真实锁屏唤醒。后台启动、托盘、恢复、键盘及测试窗口覆盖详见[任务记录](tasks.md)。真实 macOS 对照、三类独立账号授权和真实 Chrome 多配置宿主仍需对应设备或隔离账号。

## 构建和回归

从 apps/windows 运行。默认套件不启用交互或实时时长。基线默认 169 项中 141 通过、28 跳过，单独启用交互后 27/27。

| 检查 | 发现 | 通过 | 失败 | 跳过 |
| --- | ---: | ---: | ---: | ---: |
| 首轮改版默认套件 | 209 | 142 | 0 | 67 |
| 首轮显式交互与真实时长 | 66 | 66 | 0 | 0 |
| 离线真实时钟单项 | 1 | 1 | 0 | 0 |
| 任务栏图标和焦点样式修正后默认套件 | 211 | 142 | 0 | 69 |
| 修正后仅启用交互 | 68 | 67 | 0 | 1 |

本次修正后复查输入框获得及移开焦点时的画刷和边宽、主窗口 ICO 多尺寸资源、托盘启停及 EXE 关联图标。两个真实时长用例保留首轮结果，本轮未重跑。改版后构建 0 警告、0 错误。首轮默认跳过项包括 66 个交互用例和 1 个离线真实时钟用例，分开重跑。

- `dotnet build` 核对所有项目，再执行 `dotnet test --no-build`。旧 TabControl、即时新建和合并保存的定位已改为新路径，保留重读配置、身份、排序、取消、快照和解除断言。
- 当前 PowerShell 进程设置 `YTIV_INTERACTIVE_TESTS=1`、`YTIV_DURATION_TESTS=1` 后运行 `dotnet test tests/Ytiv.Interactive.Tests --no-build`。TrayTimerGrantsThenWaitsForManualEnd 使用真实托盘定时器、合成应用身份、空格按下事件，等待 30 秒自动许可，显式返回，再等 60 秒手动确认。
- `YTIV_DURATION_TESTS=1` 下 `dotnet test tests/Ytiv.Offline.Tests --no-build --filter SystemClockGrantAndEarlyEnd`，1/1，约 4 分 31 秒，覆盖许可过期和提前结束。
- 按开发说明设置隔离浏览器路径和 `YTIV_TEST_PORT=1`，运行 `npm.cmd --prefix ../../extensions/chrome run test:browser`，10/10，约 36 秒。使用测试端口，未操作日常浏览器或更改宿主注册。

## 精简安装包

同机同版本 0.3.0-beta.1，win-x64 框架依赖单文件。基线和加入图标后的最终构建均执行 `./installer/build.ps1`，包括扩展测试和 `verify-payload.ps1`。新增依赖限于桌面项目 WPF-UI 4.3.0 和传递依赖 WPF-UI.Abstractions 4.3.0，MIT 许可随桌面程序集内嵌。

| 文件 | 35d759e 字节 | 本次字节 | 增量 |
| --- | ---: | ---: | ---: |
| Ytiv.Desktop.exe | 28,882,466 | 35,736,306 | +6,853,840（23.73%） |
| Ytiv.Host.exe | 179,267 | 179,267 | 0 |
| 安装包 | 6,623,810 | 8,371,413 | +1,747,603（26.38%） |

单文件均通过架构、体积和版本检查。使用已有 x64 运行时执行本次发布目录中的 `Ytiv.Desktop.exe --verify-ui`，返回 0。仅验证临时空配置下无网络依赖的首帧、主题及图标布局。未断开机器网络。未签名、未发布。离线测试覆盖旧配置、占用回退、注册冲突和清理，未在日常用户环境执行真实安装、升级、回退或卸载。
