# Tasks

按[界面规格](specs/windows-desktop-ui/spec.md)逐项实施。每个行为先从用户可见入口写测试，确认因目标行为缺失而失败，再做最小实现，复跑原用例和相关回归。已有行为保留通过基线。逐项记录测试名、命令、首次失败原因及通过结果。控件改名、环境错误、未发现或跳过测试不算行为失败或通过。工具、文档与联合验收按检查项记录，缺设备、账号或权限的任务保持未勾选。

## 1. 依赖与公共外观

- [ ] 1.1 按 [Windows 开发说明](../../../docs/windows-development.md)记录构建、默认和交互测试、桌面发布物及安装包字节数。用合成数据留存 Mac 对照界面与 Windows 旧版基线。仅在桌面项目固定 WPF-UI 4.3.0，核对依赖、许可、还原和构建。
- [ ] 1.2 先测 UI21 系统换肤后主窗口和已开弹窗同步更新、输入与焦点保留，再接入共享主题资源。逐个复验新增弹窗、后台启动和关闭重开。

## 2. 双栏、详情与窗口入口

- [x] 2.1 先测 UI01 启动显示当前状态，侧栏单击具体模式即见详情，再以有序模式列表和固定底部操作替换标签页。迁移 DesktopTests 和 AccessibilityTests 的导航定位，保留行为断言。
- [x] 2.2 先测 UI04 详情分组、空条件、直接可见的规则和顶部启停结果，再实现只读摘要和即时开关，复验重启及写入失败。
- [x] 2.3 先测 UI04 右键和工具栏复制产生独立、停用且选中的副本，再接入对应操作，核对右键目标与当前选择不同的情形。
- [x] 2.4 先测 UI04 侧栏拖动和键盘调序后选择仍跟随同一模式，再接入排序，重启核对顺序与身份。
- [x] 2.5 先测 UI05 右键和详情删除均指明目标、取消不删除，再实现确认和删除后的选择回退，覆盖最后一个模式。
- [x] 2.6 先测 UI02 隐藏后经托盘和重复启动回到当前状态，再迁移唤回路径。复验后台运行、单实例、显式退出和 UI03 损坏配置优先恢复的两条路径。
- [x] 2.7 先测 UI21 最小尺寸长名单下键盘仍可选模式并访问侧栏底部，再调整双栏宽度和滚动。复验 100% 与 150% 缩放、焦点和访问键。

## 3. 模式编辑弹窗

- [x] 3.1 先测 UI06 侧栏、空闲页和 Ctrl+N 新建后取消不落盘，再实现空白草稿、顶部取消与保存。更新 CreateProfilePersistsSelection 及依赖立即创建的测试，保留成功保存和重启断言。
- [x] 3.2 先测 UI07 工具栏和右键编辑时只有保存才提交启停及字段，再接入编辑草稿、校验、失败保留和本次规则提示，复验原快照。
- [x] 3.3 先测 UI08 选择日历弹窗可多选、取消勾选、完成返回和逐项移除，再接入当前来源名称，覆盖含逗号旧名称、同名、空目录和读取失败。
- [x] 3.4 先测 UI08、UI10 手填日历名、标签与域名的分隔符、空格及旧多行输入，再实现输入处理。复验非法和重复项不会部分保存。
- [x] 3.5 先测 UI09 添加应用时同名程序和打包应用可区分，再接入目录多选、浏览 EXE、手填标识和逐项移除，复验图标缺失、失效路径、未知标识及目录失败。
- [x] 3.6 先测 UI10 两组分段选择的顺序及保存后的策略含义，再实现选择与网站风险提示，复验不限制时原名单仍可见且不会被清空。

## 4. 设置与连接

- [x] 4.1 先测 UI11 从底部和 Ctrl+, 打开的设置分组顺序相同，再实现统一弹窗，复验二级操作结束后返回原分组和焦点。
- [x] 4.2 先测 UI11 自动专注开关立即生效且无来源不能开启，再改为独立提交，复验登录启动失败回读和关闭设置后重启。
- [x] 4.3 先测 UI11 三项提醒分别立即保存且后台错误首次打开仍可见，再接入偏好与通知反馈，复验开关联动和测试通知失败指引。
- [x] 4.4 先测 UI12 预设与自定义时长只有点完成才写入，再实现时长草稿。更新原合并保存测试，核对关闭、非法值、写入失败、许可截止及期间更改的其他设置。
- [x] 4.5 先测 UI13 从设置选择来源，取消返回原调度、确认才切换，再实现二级弹窗。用合成响应复验 Google 与 Outlook 多选、Notion 映射、迟到结果及切回复用。
- [x] 4.6 先测 UI14 刷新和断开的目标、确认取消及凭据清理失败提示，再接入最近成功、离线截止、重连和清理重试，复验令牌清空和反馈脱敏。
- [x] 4.7 先测 UI15 设置首次打开和保持打开期间注册、同步、无痕及失联状态可辨，再迁移状态展示，复验重连与不同配置覆盖范围。
- [ ] 4.8 先测 UI15 二级引导能定位目录、复制路径、修复及取消移除，再接入安装与修复操作，复验冲突保护和主动移除。
- [x] 4.9 先测 UI03 首次引导可跳过、设置日历或进入 Chrome 安装，再接入相应弹窗和重开入口，复验跳过不发起授权。

## 5. 当前状态、拦截与解除

- [x] 5.1 先测 UI16 不同空闲原因的提示和创建模式、设置日历入口，再实现空闲视图，复验无解除入口。
- [x] 5.2 先测 UI16 日程、模式、倒计时、结束时间、操作、许可剩余秒数与规则按序可见，再实现专注视图，复验改期、离线、切换和当前名单快照。
- [x] 5.3 先测 UI17 切离后打开当前状态，顶部提示展示原因和结束时间，继续专注只收起提示，再接入定向放行和返回原窗口，复验草稿保护、过期窗口、恢复失败及覆盖不足。
- [x] 5.4 先测 UI18 手动入口在弹窗内选择应用或网站，定向入口锁定目标，再接入预填、选择及手输，复验无效、已允许目标和过期 Chrome 请求。
- [x] 5.5 先测 UI19 长按中输入锁定、进度可见、中断清零，再更新放行交互。复跑 ReleaseTests，覆盖鼠标、空格、失焦、29 秒中止、30 秒自动完成和到期。
- [x] 5.6 先测 UI20 标题、跳过范围、提交后等待与确认的顺序，再更新提前结束弹窗，复验非空理由、60 秒手动确认、取消、替换、会话切换和理由清除。

## 6. 跨端验收与交付

- [x] 6.1 在 apps/windows 执行 `dotnet build` 和 `dotnet test --no-build`，按开发说明在独立会话启用 YTIV_INTERACTIVE_TESTS 后执行 `dotnet test tests/Ytiv.Interactive.Tests --no-build`。记录发现、通过、失败和跳过数，核对原有断言覆盖。
- [ ] 6.2 按 UI22 对照 [Mac 窗口测试](../../../apps/macos/YtivUITests/ProfileWindowTests.swift)和[拦截测试](../../../apps/macos/YtivUITests/AppInterceptionTests.swift)，用合成数据在两端执行 UI01–UI20 的共有路径。逐项记录入口、分组、弹窗层级、焦点返回、保存与取消结果，附脱敏对照图并标注平台差异。
- [ ] 6.3 在 Windows 11 x64 实测 UI21 的浅色、深色、高对比度、默认与最小尺寸、100% 与 150% 缩放、键盘及屏幕阅读器，检查所有弹窗和长内容。
- [ ] 6.4 用专用测试编辑器、隔离 Chrome 配置和真实时长复验托盘、锁屏中断、返回窗口、未保存内容、同步降级及解除。禁止操作日常应用或记录浏览内容。
- [ ] 6.5 用独立测试账号复验三类来源授权、取消、断开和重连，不记录凭据、日程正文或解除理由。
- [ ] 6.6 按现有 installer/build.ps1 和 verify-payload.ps1 流程构建精简安装包，与 1.1 同条件比较体积。实测已有运行时下离线启动、图标资源、旧配置升级、托盘、宿主和回退。
- [x] 6.7 更新 [Windows 桌面说明](../../../docs/windows-desktop.md)和受影响的测试说明，逐条核对新入口。检查新增文件、`git diff --check` 和 `openspec validate --all --strict`。

## 实施记录

在 apps/windows 下运行。下文「交互 + 名称」表示仅当前 PowerShell 进程设置 `$env:YTIV_INTERACTIVE_TESTS='1'` 后运行 `dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter "名称"`，多项用 `|` 连接。截图仅在设置 YTIV_UI_SHOTS 时写到指定的本地目录。

- 1.1　35d759e，Windows 11 x64，SDK 10.0.405，桌面运行时 10.0.16。dotnet build 零警告零错误，dotnet test --no-build 发现 169，通过 141，跳过 28。显式交互 27/27。installer/build.ps1 含 verify-payload，桌面 28,882,466、宿主 179,267、安装包 6,623,810 字节。交互 FocusPreview 留存旧版合成窗口。桌面精确引用 WPF-UI 4.3.0，仅传递 WPF-UI.Abstractions 4.3.0，MIT，dotnet build 还原成功且无警告。已读 Mac 视图和两组 XCTest，缺 Mac 实机截图。

- 1.2　交互 ThemeKeepsOpenDraft 首次深色下窗口仍为浅色。将动态背景绑定移到 FluentWindow 初始化之后，与 BackgroundLaunch、KeyboardReleaseResets 共 3/3 通过。系统设置实际切换及全部弹窗复验见第 6 组。

- 2.1–2.7　交互 SidebarOpens|DetailLists|MenuCopies|NamedDeletion|RestoreBackupBefore|MinimumWindow|ReorderKeeps|CloseToTray|TogglePersists|DragChanges|DuplicateIs|DeleteOnly|CorruptFile|ThemeKeeps，14/14 通过。SidebarOpensReadOnlyDetails、MinimumWindowKeepsActions 首次启动列表不可见，DetailListsRulesAndEmptyTrigger 缺少空条件及直接名单，MenuCopiesItsOwnTarget 没有右键菜单，ReorderKeepsSelection 拖动非选中项把 a 改选为 b，NamedDeletionCanBeCancelled 缺少指名确认。旧版已有启停、复制、托盘、恢复、拖动基线，CloseToTray 从模式详情关闭后复验，补测 RestoreBackupBeforeEditing。键盘编辑及 DPI 随编辑弹窗复验。

- 3.1、3.2　交互 CancelCreation|EditFailureKeeps|CreateProfilePersists|KeyboardEditing|DragChanges|DeleteOnly|TogglePersists，7/7。首次新建已写文件，编辑未打开草稿。新建取消及关闭、编辑启停取消、锁文件写入失败后重试、当前快照及重新读取、两档 DPI 键盘保存通过。

- 3.3–3.6　交互 PickCalendars|BatchInput|PolicySegments|ApplicationIdentities|MissingPath|EditCopy|EditFailure|KeyboardEditing|CancelCreation，9/9。首轮没有多选与添加应用入口，无重定向提示，混合分隔输入无法保存。复验含逗号名称、取消勾选、移除、重复域名、手填同名不同路径、旧标识、打包标识、失效路径、两类策略。多项断言显式按序列比较。日历使用已选资源缓存，无额外授权。真实目录与文件选择器另列。

- 4.1–4.9　交互 WelcomeOffers|SettingsOrder|ImmediateReminders|ConnectionDialogs|CalendarApply|RetryCleanup|LoginControl|GeneralPreferences|CalendarControls|SkipAndReopen|BrowserSettings 11/11，ChromeRemoval|FailedToggle 2/2。SettingsOrderAndNoSource、ImmediateRemindersIgnoreDurationDraft、ConnectionDialogsReturnToSettings 首次没有所属设置窗口，WelcomeOffersSetupWithoutAccess 首次唤回没有引导弹窗。复验独立开关、无来源、时长取消及锁文件重试、日历确认及取消、断开取消与清理、Chrome 探测与无痕状态、失联重连、隔离注册及确认移除、引导重开。真实服务和系统通知见联合验收。

- 5.1–5.6　交互 IdleExplains|CountdownAnd|InterceptionProtects|ReleaseTests|KeyboardRelease|ThemeKeeps|CloseToTray，17/17。首次空闲缺联动提示、没有独立大号倒计时、草稿关闭未回状态、手动入口未弹窗、长按未锁理由、空理由仍可提交。复验改期与许可秒数、拦截收起和再触发、定向目标、旧标签、空格及鼠标捕获、锁屏及睡眠消息、29 秒中断、30 秒完成、60 秒手动确认、替换与过期请求。

- 2.6、4.5　交互 ReopenWithDraft|KeyboardTray|NoCalendarSource|CalendarMissingClient|CalendarApply|ThemeKeeps|InterceptionProtects，7/7。全量运行曾发现引导占用时托盘唤回不可见，新增测试复现草稿隐藏后不能恢复，缺客户端 ID 时仍能发起连接。改为逐层恢复窗口，选来源前检查已有授权或客户端配置。无来源测试由 CalendarReadFailureAndNoSourceKeepManualEntry 改名 NoCalendarSourceKeepsManualEntry，测试范围限于无来源。

- 3.4、3.5　交互 InstalledPicker|DetailShowsApp|FailedCatalog|FocusPreview|ApplicationIdentities|InterceptionProtects|MissingPath，7/7。InstalledPickerSeparatesIdentitiesAndShowsIcons 首轮只有复选图标，DetailShowsAppNameAndKeepsPathAvailable 首轮直接显示原始路径。修正选择器图标和详情展示。FailedCatalogKeepsManualAppEntry 验证目录失败回退。BatchInputRejectsDuplicates 加入重复日历后首次仍可保存，移除手填时自动去重后通过。目录按合成数据注入，浏览路径识别在离线测试中覆盖，未自动操作系统文件对话框。

- 4.4、5.3　在交互进程执行 `dotnet test --no-restore --filter "ForegroundTests|ImmediateReminders"`。LateMinimizeCannotFollowChangedProfile 首轮把迟到的最小化结果归给同一日程的新模式。ImmediateRemindersIgnoreDurationDraft 首轮开关覆盖时长错误提示。修正后离线 6/6、交互 1/1。

- 1.2、2.7　AccentIsReadableInEveryTheme 首次深色强调文字和背景对比不足。WPF UI 4.3.0 的高对比度资源有缺失，改为完整基础主题叠加系统画刷。SidebarShortcutsAtMinimumSize 在测试 STA 还原按键状态，96 和 144 DPI 均通过 Ctrl+N、Ctrl+,、Alt+C、Alt+U。

- 2.5、2.7　交互 MinimumWindow|NamedDeletion|SidebarShortcuts|BatchInput|FocusPreview|ThemeKeeps|AccentIs，7/7。首轮最小尺寸下排序手柄、编辑按钮与滚动条间距不足。增加边距并重新截图。长名称删除提示加滚动后 NamedDeletionCanBeCancelled 在布局前找不到文字，改在布局后复核原指名断言。

- 4.5　交互 SourceMapping|CalendarApply|RetryCleanup|ConnectionDialogs|CalendarMissing，5/5。SourceMappingOnlyCommitsAfterExplicitSelection 首次未选择日期就能确认，改为选定有效列才允许提交。合成 Outlook 多选、Notion 日期和备注、口令清空、切回免登录复验通过。

- 4.3、4.8　BackgroundNotificationFailureSurvivesUntilSettings 通过。用替代通知发送器核对后台失败首次打开显示和测试通知失败后更新。ChromeRemovalRequiresConfirmation、RegisterBothViewsAndRepairMissingFile、PreserveUnknownRegistrationChangesAndOptOut 已通过。引导中显示目录与复制路径的入口已检查，未改动个人剪贴板或打开真实导出目录，4.8 保持待验。

- 6.2–6.6　见[Windows 验收记录与 34 张窗口截图](acceptance.md)。NativeMinimizeAndRestoreKeepDraft 使用专用窗口，TrayTimerGrantsThenWaitsForManualEnd 用合成前台与真实托盘计时，SystemClockGrantAndEarlyEnd 真实时长回放 1/1，隔离 Chrome 10/10。未在系统中切换缩放、主题、启用讲述人或实际锁屏。Mac 实机、真实账号、系统通知与登录、真实多配置宿主和安装升级回退未验。两次同条件构建对比，桌面 35,515,122、宿主 179,267、安装器 8,318,952 字节，verify-payload 和单文件 --verify-ui 均通过。

- 6.1　`dotnet build` 成功，0 警告、0 错误。`dotnet test --no-build` 发现 209，142 通过，0 失败，67 跳过。当前进程启用 YTIV_INTERACTIVE_TESTS 与 YTIV_DURATION_TESTS 后 `dotnet test tests/Ytiv.Interactive.Tests --no-build` 发现 66，66 通过，0 失败，0 跳过（1 分 58 秒）。另一个离线真实时钟用例已单跑。迁移后核对原有断言。SidebarShortcutsAtMinimumSize、KeyboardEditingAtBothScales 曾在整套回放中间歇失败，DPI 切换后排空渲染队列、明确按钮逻辑焦点再回放，保留所有保存及快捷键结果断言。

- 6.7　更新 Windows 入门、开发和安装说明，核对旧入口、开发测试开关、单文件检查入口与合成截图。补测 LoginControlDefaultsOffWithoutRegistryAccess 的拒写回读及成功重开，复跑默认构建和测试。仅启用 YTIV_INTERACTIVE_TESTS 时 65 通过，1 个已另验的托盘真实时长用例按预期跳过。连续两轮 `dotnet test tests/Ytiv.Interactive.Tests --no-build --filter AccessibilityTests` 均 4/4。已核对变更和新增文件、截图范围及文档链接。根目录 `git diff --check` 无错误，`openspec validate --all --strict` 8/8。未归档或发布。

- 体验反馈（UI21）　交互 TaskbarUsesYtivIcon|FocusUsesEvenInputBorder，首轮主窗口图标为 null，焦点层实际边宽为 0,0,0,2。将现有 Mac 图标的四个 PNG 尺寸封装为 Windows ICO，同时用于 EXE、WPF 窗口与托盘。统一文本和密码框焦点层为四边 1 个逻辑单位，失焦回到默认样式。修正后 2/2。完整构建无警告和错误，默认 142 通过、69 按配置跳过。交互回归 67 通过、1 个时长用例按配置跳过。本轮未重复执行真实时长。重新核对浅色、深色截图，提取单文件 EXE 图标目检通过，未替换用户正在运行的旧实例。
