# Tasks

本清单对应 [PRD 第 6 节](../../../docs/PRD.md) 和 [技术设计](design.md)。每项完成并验证后再勾选。先完成第 0 组的仓库初始化，再进入第 1 组的工程搭建。完成 2.1 后可并行推进第 2 组余项和第 3 组。第 4 组接入两组结果，第 5、6 组完成 Mac 端操作，第 7 组打通 Chrome，第 8 组做跨模块验收。第 9 组打包供朋友内测。

**全程采用 TDD。** 每个标记为「先测」的任务按以下顺序执行。若一项包含多个行为，逐个完成循环，禁止先实现整项再补测。

1. **Red** 从对应的 PRD 或规格场景选一个行为，通过公开入口添加一个可执行测试。运行它，确认实际结果与预期的差异恰好来自待实现的行为。构建配置错误、权限缺失、测试未被发现都不算有效失败。若测试已经通过，先检查是否已有覆盖或断言过弱。
2. **Green** 只实现当前失败用例所需的行为。复跑同一用例，通过后再处理下一行为。保留测试，不跳过用例或放宽验收条件。
3. **回归与审查** 每个行为转绿后运行受影响的测试。审查时如需重构，重跑相关套件。任务记录应包含需求编号或规格场景、测试名、执行命令、首次失败原因、通过结果及必要的真机结果。全部通过后才勾选。

| 测试入口 | 可观察结果 |
| --- | --- |
| FocusCore 公开接口 | 用固定日程和可控时钟核对选中的模式、限制目标、截止时间和临时许可。预期值来自规格中的独立算例。 |
| Mac 客户端和系统交互 | 通过配置读写、用户操作和系统事件核对界面、权限、前台窗口与进程状态。 |
| Mac 安装和系统交互 | 通过可挂载的 DMG、应用包公开元数据、临时用户目录、首次使用窗口和独立 Chrome 的连接结果验收。 |
| Chrome 标签页与本机通信 | 以共享样例验证协议和域名规则，以隔离的 Chrome 配置观察实际导航、播放、重连及到期行为。 |

只在时间、系统 API、浏览器和文件系统等外部边界使用替身。需要真实授权、登录、唤醒或媒体播放的场景，先用可控输入测试对应决策，再做真机验证。第 0 组、1.1 的空工程与测试运行器、1.4 的文档按明确检查验收。第 8 组复验各阶段已覆盖的行为，发现缺陷先添加可复现的失败测试再修复。

## 0. 仓库初始化与目录结构

- [x] 0.1 按[仓库目录与职责](design.md#仓库目录与职责)创建 `apps/macos/`、`packages/FocusCore/`、`extensions/chrome/` 和 `fixtures/`，各放一份简短的职责说明。用 `git status --short --untracked-files=all` 核对四处文件可追踪，保留现有 `docs/` 与 `openspec/`。
- [x] 0.2 创建根目录 `.gitignore`，忽略仅在本地保留的根目录 `docs/` 和 `openspec/`，以及 macOS 元数据、Xcode 用户状态与构建目录、SwiftPM 缓存、Node 依赖和扩展构建产物。用 `git check-ignore -v --no-index` 验证正反例，确保工程文件、共享方案、依赖锁文件、扩展清单、测试样例和各级 README 可追踪。
- [x] 0.3 创建根目录 `README.md`，说明项目用途、首版范围、当前进度、开发工具与环境检查命令，链接可随仓库检出的目录说明。逐一核对相对链接并运行环境检查命令，标明尚未提供的构建入口。

## 1. 建立工程并验证平台接入

- [x] 1.1 在 `apps/macos/`、`packages/FocusCore/`、`extensions/chrome/` 分别准备 SwiftUI 空应用、独立 Swift 包、TypeScript 扩展的构建和测试入口。验证应用启动、Swift 包独立构建、各测试运行器可执行且能报告断言失败，规则包不导入 AppKit 或 EventKit。此步不实现业务逻辑。
- [x] 1.2 先测授权后能读取一条定时日程，拒绝后能看到授权提示且读不到日程。逐例接入日历用途说明和授权入口，在测试日历核对原事件没有变化。
- [x] 1.3 先测合法扩展能收到客户端握手响应，非预期来源无法连接。再接通 Manifest V3 扩展、Mac Native Messaging 宿主和客户端，使用独立 Chrome 配置验证双向通信。
- [x] 1.4 在根目录 `README.md` 补齐实际构建、测试、宿主注册、扩展加载和移除方法。按说明从全新检出的工作区完成构建、测试、连接与清理，检查 Git 状态中没有新增构建产物。

**Phase 1 验证记录**

| 任务 | 测试与首次失败 | 完成验证 |
| --- | --- | --- |
| 1.1 | SwiftPM、Xcode 和 Node 运行器分别通过临时失败断言验证，随后移除故意失败的探针。 | `xcrun swift test --package-path packages/FocusCore` 通过依赖边界检查。Xcode 宿主启动，扩展编译产物通过检查。 |
| 1.2 | `CalendarProbeTests` 首次得到 unavailable，拒绝时仍查询事件，授权用途说明也曾缺失。分别修正并复测。 | 用 README 中的 `xcodebuild` 测试命令启用 `TEST_RUNNER_YTIV_TEST_CALENDAR`，全部 10 项通过。拒绝路径使用隔离输入。真机 `LiveCalendarTests/testReadOnlyTimedEvent` 读取到非全天事件，读取前后快照相同。 |
| 1.3 | `HostTests` 先缺少回复帧，随后复现错误来源仍收到回复。扩展测试先复现合法响应未识别、错误响应误报成功及注册文件缺失。 | `npm --prefix extensions/chrome test` 通过 5 项。Mac 宿主测试验证正常响应、来源和消息拒绝。独立 Chrome for Testing 配置显示已连接，客户端退出后重新检查能识别断线。 |
| 1.4 | 从独立临时 Git 索引检出 33 个文件，排除本地文档、依赖和缓存。 | 按 README 执行 Swift 包测试、npm ci、扩展测试及 Xcode build test。默认跳过真实日历测试，另在主工作区显式运行通过。用临时配置注册、加载、连接并移除宿主，核对无未暂存差异或新增构建产物。 |

## 2. 专注模式与本地配置

依据 [模式规格](specs/focus-profiles/spec.md)。

- [x] 2.1 先测无条件模式可保留、复制后标识独立且默认停用、修改副本不影响原模式。再建立带顺序、启用状态、标签、日历和两套名单的模式模型（A02）。
- [x] 2.2 先测屏蔽 `youtube.com` 同时命中 `www.youtube.com` 且放过 `notyoutube.com`，用 `fixtures/` 保存共享样例。逐例实现应用和网站的不限制、黑名单、白名单及交叉判定（A06）。
- [x] 2.3 先测重新打开后模式、顺序和全局设置保持不变，损坏文件会报错且原文件保留。再用隔离目录实现本地 JSON 读写与校验。
- [x] 2.4 先测从列表创建、编辑、复制、启停、拖拽和删除后的可见结果，包括删除副本后原模式仍在。按交互逐项接入 SwiftUI 列表与编辑器（A02）。
- [x] 2.5 先测按 PRD 第 1 节配置日语面试模式后重开可看到原选择，设置网站限制时可见重定向提示。再接入已安装应用选择器、日历、标签与域名编辑。

**Phase 2 验证记录**

| 任务 | 先测到的失败 | 通过结果 |
| --- | --- | --- |
| 2.1 | `testCanKeepProfileWithoutTriggers` 未保留无条件模式，`testCopyIsDisabledAndIndependent` 的副本沿用原标识和启用状态。 | 模式可留空触发条件，副本标识独立且停用，原名单不变。 |
| 2.2 | `testSharedDomainRules` 放过根域及子域，`testSitePermissionCannotBypassApplicationRules` 放过受限应用。 | 9 组共享样例及应用和网站交叉策略均通过。 |
| 2.3 | `testReopenRestoresOrderAndGlobalSettings` 重开丢失配置，`testCorruptionBlocksOverwrite` 和 `testInvalidSettingsNeverReplaceGoodData` 复现覆盖风险。 | 隔离目录读写、顺序和全局时长恢复、损坏保护均通过。 |
| 2.4 | `ProfileLibraryTests` 起初无法创建草稿、复制后选中错误，保存重试后错误未清除。`testCreateAndDeleteCopy` 初始找不到新建入口。 | 模型验证编辑、取消、排序持久化和失败重试。XCUITest 验证新建、复制、启用、删除确认和重新打开编辑页。 |
| 2.5 | `testInterviewFormRoundTrip` 重开后日历、标签和域名丢失，`testPickedApplicationsUseBundleIDsAndRejectInvalidURLs` 未解析应用标识，`testEditorShowsRulesAndWarning` 未找到日历输入框。 | 模拟日语面试配置重开、应用标识去重和无效路径处理均通过。界面测试确认各输入入口及重定向提示存在。 |

从仓库根目录运行以下命令。Mac 测试均使用隔离配置，未重新申请日历访问。拖拽重排和文件选择结果由状态与表单测试覆盖，未对真实应用做拦截。

- `xcrun swift test --package-path packages/FocusCore` 通过 8 项。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 通过 14 项，跳过 1 项需显式授权的日历测试。
- 同一命令改用 `-scheme YtivUI` 通过 2 项窗口测试。
- `npm --prefix extensions/chrome test` 通过 5 项。

## 3. 日程匹配与单模式选择

依据 [日历规格](specs/calendar-focus/spec.md)。本组从 2.1 的模式定义开始，使用可控时间，无需真实日历权限。

- [x] 3.1 先测标题和备注中的 `#JP` 命中 `#jp`，`#japanese` 和普通文字不命中。逐例实现完整标签、所属日历回退和排除停用模式、全天及取消事件（A01、A18）。
- [x] 3.2 先测重叠、多标签和同起点日程只返回一个模式且不合并名单。再按标签优先、同级后开始者优先、最后按列表顺序实现选择（A09、A12）。
- [x] 3.3 先测 09:00 开始、09:50 结束、10:00 再次开始时各自的模式和下个边界。再逐例实现起止计算、空档、同模式无缝衔接和被覆盖日程恢复（A03、A09）。
- [x] 3.4 先测修改名单后当前限制不变，改变日程结束时间会立即更新倒计时，下次专注使用新名单。再分离本次规则与可变日程时间（A13）。

**Phase 3 验证记录**

| 任务 | 先测到的失败 | 通过结果 |
| --- | --- | --- |
| 3.1 | `testFullTagInTitleOrNotesIgnoringCase` 最初未命中标题和备注。后续测试复现停用模式被选中、全天与已取消日程参与匹配、中文标点旁的标签被漏掉。 | 完整标签、日历回退、排除规则和复合标签边界均通过（A01、A18 的日程筛选部分）。 |
| 3.2 | `testEarlierTaggedEventBeatsLaterCalendarWithoutMergingRules` 错选日历模式。`testEqualMatchTypeUsesLaterStartThenProfileOrder` 在交换输入顺序后得到错误结果。 | 单一模式按标签、较晚开始、列表顺序选择。同一模式同起点的实例用稳定 ID 打破平局（A09、A12）。 |
| 3.3 | `testTwoSessionsWithBreakAndExactBoundaries` 在开始前选中未来日程且没有下一边界。重叠与相邻测试复现低优先级和无效区间导致提前重算。 | 起止时刻、空档、相邻同模式、优先覆盖及恢复均通过（A03、A09）。 |
| 3.4 | `testRuleEditsWaitForNextInstanceButEndTimeChangesImmediately` 对本次应用了新名单。`testCoveredInstanceKeepsItsSnapshotUntilItEnds` 恢复时旧名单丢失。另复现改标签、改期后的旧规则残留。 | 同一次专注沿用原规则，结束时间按日程更新。换模式、取消、移到未来和下一实例会重新判断（A13）。 |

- `xcrun swift test --package-path packages/FocusCore` 通过 24 项，其中本阶段 16 项。测试使用固定时间与虚构日程。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build build test` 构建成功，常规测试通过 14 项，跳过 1 项需显式启用的真机日历测试。
- 新增 Swift 源码和测试通过 `xcrun swift-format lint --strict`。本阶段仅完成规则包，不接入真实日历或后台调度。

## 4. 接入 Apple 日历与常驻状态

依赖第 1–3 组，依据 [日历规格](specs/calendar-focus/spec.md) 和 [Mac 规格](specs/mac-focus/spec.md)。

- [x] 4.1 先测同一重复日程的两次实例可区分，日历名、标题、备注及起止时间完整。再转换 EventKit 输入并在测试日历核对匹配结果（A01、A15）。
- [x] 4.2 先测启动、改期、取消及唤醒后状态对应实际时刻，跨越结束时刻不重启计时。再接入日程边界、变更和唤醒事件并实测（A03、A08、A13）。
- [x] 4.3 先测撤权后变为空闲并提示重新授权，恢复权限后重新匹配当前日程。再接入权限变化，实测两次状态转换（A18）。
- [x] 4.4 先测关闭主窗口后菜单栏仍自动切换并显示剩余时间，重新打开可见当前日程和生效名单。逐项实现状态界面、设置页与登录启动开关，重新登录核对开关效果。

**Phase 4 验证记录**

本轮按用户确认采用隔离测试验收。未主动让设备睡眠、注销账号、切换系统日历权限或修改真实登录项。下表区分本机窗口实测、隔离输入和待手动复验的部分。

| 任务 | 先测到的失败 | 验证结果 |
| --- | --- | --- |
| 4.1 | `CalendarFeedTests` 最初无法生成有效的日程实例，转换后的日程也不能选出模式。 | 内存 EventKit 日历与事件验证字段、重复实例区分、改结束时间保持 ID、日历名称匹配。单独启动的 `LiveCalendarTests` 在等待授权响应时中止，未计入通过。 |
| 4.2 | `FocusMonitorTests` 初始无法恢复进行中日程，边界时剩余时间仍为零，改期后仍显示原时长。迟到的旧读取曾恢复已取消的日程。 | 可控时间配合定时器、变更与唤醒通知验证启动、结束、改期、取消、跨越结束时刻及旧结果丢弃。 |
| 4.3 | `testRevokingAndRestoringAccessStopsReadsAndReevaluates` 撤权后仍读取并保留旧名单和倒计时。 | 隔离权限状态下撤权停止读取、回到空闲，恢复后重算。设置界面提供重新授权入口。 |
| 4.4 | `testBackgroundScheduleAndReopen` 初始缺少菜单栏入口，设置入口缺失。`LoginItemTests` 未反映批准与注册失败，宿主测试未记录握手时间。 | 本机 XCUITest 关闭窗口，模拟日程到点后菜单栏出现倒计时，从菜单栏重开核对标题、模式及网站。设置页和握手记录通过，登录注册与再次启动使用隔离状态验证。 |

- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 通过 23 项，显式启用的真机日历测试默认跳过 1 项。
- 同一命令改用 `-scheme YtivUI` 通过 4 项。`xcrun swift test --package-path packages/FocusCore` 通过 24 项，`npm --prefix extensions/chrome test` 通过 5 项。
- 待手动复验：真实测试日历端到端匹配和改期、整机睡眠、系统撤权与恢复、注销后登录自启。操作步骤见[macOS 开发说明](../../../docs/macos-development.md#可选的系统验收)。

## 5. 单目标放行与提前结束

依赖第 4 组，依据 [例外规格](specs/focus-exceptions/spec.md)。

- [x] 5.1 先测默认放行 3 分钟，改为 5 分钟后重启和切换模式仍沿用设置。再接入全局 1、3、5、10 分钟和自定义时长，解锁时不能另选时长（A10）。
- [x] 5.2 先测填写理由后连续按满 30 秒立即放行。逐例用空白理由、单击后等待、29 秒松开再按 1 秒和取消验证不会误放行，再接入长按按钮和进度提示（A07）。
- [x] 5.3 先测从放行起第 179 秒仅目标可用、第 180 秒重新受限，切换实例后长按和许可均失效。再按实例及目标管理截止时间，覆盖自定义时长并检查配置和日志不保存理由（A07、A10、A14）。
- [x] 5.4 先测提交非空理由后第 59 秒不可确认、第 60 秒仍须手动确认，取消不跳过。再实现提前结束，核对只跳过当前实例、恢复其他日程且不改写日历（A15）。

**Phase 5 验证记录**

本阶段验证规则判定、状态变化和操作界面。实际切离 Mac 应用和重定向 Chrome 标签页分别属于第 6、7 组。使用临时配置、虚构目标和隔离日程，未改写 Apple 日历。

| 任务 | 先测到的失败 | 通过结果 |
| --- | --- | --- |
| 5.1 | `testGlobalAccessDurationSurvivesModeChangesAndRelaunch` 修改后仍读到默认 3 分钟，设置页起初不存在时长选择器。 | 预设与自定义时长可保存，重开和切换模式后仍生效，拒绝非正数。放行弹窗无时长选项。 |
| 5.2 | `testContinuousPressCompletesExactlyOnceAtThirtySeconds` 最初未放行，空白理由、松开与取消测试复现误放行，窗口测试找不到入口。 | 可控时钟验证 29 秒松开再按 1 秒无效，连续 30 秒只放行一次。界面测试验证单击不放行、实际按住 31 秒无须二次确认。 |
| 5.3 | `testOnlyExactTargetIsAllowedForThreeMinutesAfterGrant` 第 179 秒未放行，跨模式测试中全局 5 分钟仍变成 180 秒。 | 应用与网站及不同主机名互相隔离，180 秒到期。切换日程和模式清除许可与进度，自定义时长不追溯已有许可。检查临时配置未写入理由，复核无理由日志输出。 |
| 5.4 | `testEarlyEndWaitsForExplicitConfirmationAndCanBeCancelled` 无法在第 60 秒确认，调度测试中当前日程未跳过。 | 验证空白、59 秒、60 秒手动确认、中途取消和过期确认。只排除当前实例，重算被覆盖的日程，后续重复照常。 |

- `xcrun swift test --package-path packages/FocusCore` 通过 30 项，`npm --prefix extensions/chrome test` 通过 5 项。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 通过 27 项，跳过 1 项可选真实日历测试。
- 同一命令改用 `-scheme YtivUI`，8 项界面测试全部通过。60 秒完整等待和到期后重新判定使用可控时钟，界面验证提前结束的取消路径。

## 6. Mac 前台应用软拦截

依赖第 4、5 组，依据 [Mac 规格](specs/mac-focus/spec.md)。

- [x] 6.1 先测已在前台和再次激活的受限应用均被切离，允许的应用保持可用。再接入专注开始、模式变化和前台切换事件，在 Mac 上实测（A04）。
- [x] 6.2 先测拦截提示可见且输入法、认证和 Ytiv 解锁入口可用。再实现提示与必要系统例外，用未保存的测试文稿核对进程与内容保留。
- [x] 6.3 先测放行一个应用不影响其他应用，到期时即便未切换窗口也重新拦截。再将许可变化接入前台检查，并验证切换模式撤销许可（A07、A14）。
- [x] 6.4 先测隐藏请求失败但实际已切离，以及请求成功但仍在前台，再按原受限进程的实际状态决定是否提示手动切离（A04）。
- [x] 6.5 先测迟到的隐藏通知应撤下警告，再处理隐藏和失去激活，核对重复拦截、进程变化与已关闭提示不会被旧检查影响（A04）。
- [x] 6.6 使用隔离的 YtivTestPad 复验首次和再次切离后仅显示正常拦截提示，进程和未保存文字保留（A04）。

**Phase 6 验证记录**

| 任务 | 先测到的失败 | 通过结果 |
| --- | --- | --- |
| 6.1（A04） | `testFocusStartAndReactivationCutAwayOnlyRestrictedApp` 中受限应用仍在前台，`testFocusStartsOverAnUnsavedDocument` 中真实测试窗口未被隐藏。 | 专注开始时和重新激活后均切离受限应用。隔离测试中白名单内的 Obsidian 保持可用。 |
| 6.2（必要系统功能） | `testEssentialSystemActionsStayAvailableEvenWithEmptyWhitelist` 中系统服务和 Ytiv 被拦截，窗口测试最初找不到提示。`testHideRefusalShowsFallbackWithoutRepeatedFocusStealing` 复现日历刷新时重复弹出提示。 | 空白名单下保留 Ytiv、输入法、认证和系统设置入口，普通应用仍受限。系统拒绝隐藏时显示提示，日历刷新不会重复抢占前台。窗口测试核对提示、原因、结束时间、解锁入口与未保存文稿。 |
| 6.3（A07、A14） | `testGrantOnlyAllowsOneAppAndExpiryChecksUnchangedForeground` 中放行后提示残留、未返回原应用，到期未重新拦截。`testModeChangeRechecksFrontmostAndDiscardsPreviousNotice` 切换模式后保留旧提示。 | 许可只对目标应用生效，默认 179 秒仍放行，180 秒到期。模式切换撤销许可并清除旧提示。`testDirectGrantReturnsToDraftAndExpiresWithoutSwitch` 实际按住 31 秒后返回原进程和原文稿，持续停留在该窗口，1 分钟许可到期后再次隐藏。 |
| 6.4（A04） | `testHideRefusalWithSuccessfulSwitchDoesNotWarn` 首次在已切离时收到 true，`testAcceptedHideStillWarnsIfRestrictedAppRemainsActive` 首次在应用仍在前台时收到 false。 | 正常提示立即展示，延迟后只读复核，按实际结果决定警告。两项回归均通过。 |
| 6.5（A04） | `testLateHideClearsWarningWithoutAnotherActivation` 首次在迟到的隐藏通知后仍为 true。 | 通知只复核已有警告。此用例及 `testHiddenOrReplacedProcessDoesNotWarn`、`testReplacedOrDismissedNoticeIgnoresPendingChecks`、`testHideRefusalShowsFallbackWithoutRepeatedFocusStealing` 通过。 |
| 6.6（A04） | 手动复测中，从隐藏状态直接重开偶尔无提示。`testReactivationWithStaleHiddenFlagStillIntercepts` 复现前台进程已激活但隐藏标记尚未刷新时拦截为空。 | 隐藏标记只参与警告复核。该单元测试恢复通过。 |

**0.4.0 后的误报回归**　使用 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath "$TMP/build" test -only-testing:YtivTests/ApplicationGuardTests`，单项在过滤器后追加测试方法名。以临时目录作为 TMP，移除过滤器后完整运行，15 项前台拦截测试全部通过。全组 134 项通过，跳过两个需要指定真实日历的 LiveCalendarTests。没有操作实际微信窗口。

在临时项目副本中仅将测试客户端的应用标识改为 `local.ytiv.guardtest`，通过 `xcodegen generate` 生成隔离工程，避免占用已安装应用的标识。在副本的 apps/macos 下运行 `xcodebuild -project Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO -derivedDataPath "$TMP/ui-build" test -only-testing:YtivUITests/AppInterceptionTests/testFocusStartsOverAnUnsavedDocument -test-iterations 2`。首次自动化初始化曾超时。恢复后原断言只接受隐藏，遇到仅切回 Ytiv 时会超时。按规格复核「已隐藏」或「测试进程已失去激活且前台为本次测试客户端」，两次重复均通过，活动记录覆盖两种结果。首次及再次切离均无异常警告，正常提示、临时放行入口、测试进程和未保存文稿均保留。

**原阶段验收记录**

- 使用独立临时配置、模拟日程和本机测试应用 `YtivTestPad`，没有操作真实微信、Obsidian 或私人文稿。系统认证和输入法采用隔离测试，未触发真实认证或切换输入法。
- `xcrun swift test --package-path packages/FocusCore` 通过 30 项，`npm --prefix extensions/chrome test` 通过 5 项。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 通过 32 项，跳过 1 项可选真实日历测试。
- 同一命令改用 `-scheme YtivUI`。原有 8 项通过，2 项新用例首次整套回归读取窗口状态过早。改为异步等待 AppKit 更新，使用 `-only-testing:YtivUITests/AppInterceptionTests` 复跑这 2 项通过。

## 7. Chrome 网站限制与连接恢复

依赖第 1、2、4–6 组，依据 [Chrome 规格](specs/chrome-focus/spec.md)。

- [x] 7.1 先测重连收到最新完整状态，旧实例、乱序修订和畸形消息不能覆盖当前策略。再实现并记录连接、状态同步、解锁请求和解除消息，双方运行同一套协议样例。
- [x] 7.2 先测受限站点经新访问、外链、刷新或后退均进入拦截页，允许站点的资源正常加载。复用 2.2 的样例，逐例接入顶层导航限制和扩展本地拦截页（A06）。
- [x] 7.3 先测不同窗口中的 ChatGPT 仍可用，已打开的 B 站与 YouTube 在原标签页被替换。再接入规则切换和放行到期时的全窗口检查，实测后台视频停止（A05）。
- [x] 7.4 先测仍受限时不可返回、解除后仅点击按钮才返回原网址、已关闭标签不重开。再保留原网址并展示模式、站点和解除时间（A11）。
- [x] 7.5 先测只有申请的站点获准访问，超时后现有页面重新受限，切换模式后旧请求失效。再将站点请求接入 Mac 端长按流程，并验证默认与自定义放行时长（A07、A10、A14）。
- [x] 7.6 先测正在保护网站时断线 5 秒重连不拦 Chrome，超过 10 秒仍未连接则限制并提供修复、解锁入口。再实现连接监控并覆盖恢复连接及无需网站限制的模式（A16）。
- [x] 7.7 先测客户端退出后扩展在原定截止时间解除限制，保留手动返回入口且重连不重放旧策略。再实现独立到期与唤起校验，用测试客户端退出复验（A17）。
- [x] 7.8 先测无痕未授权和第二个配置未启用时的覆盖提示，缺少无痕权限不会单独触发整浏览器限制。再显示连接状态和授权指引，用隔离配置实测。

**Phase 7 验证记录**

基于 Phase 6 提交 `38fdb18`，使用 Xcode 26.2、Node.js 24.22.2、Chrome for Testing 156.0.8078.4。Chrome 使用独立临时目录和本地响应的网页，视频使用可播放的 MediaStream，未操作个人浏览器配置、真实账号或日历。

| 任务 | 首次失败与回归发现 | 验证结果 |
| --- | --- | --- |
| 7.1 | `testSyncReturnsCompleteIdleStateOnEveryConnection` 只收到 0 字节，`testSharedProtocolReplacesRulesAndClearsAtEnd` 缺少活动规则，`protocol.test.js` 起初拒绝有效快照。 | 两端共用 `fixtures/chrome-protocol.json`。检查每次同步均含完整规则或解除消息。额外在隔离浏览器发送旧实例、低修订、非法域名数据和错误版本，均未解除限制，随后有效高修订解除成功。 |
| 7.2（A06） | `sites.test.js` 放过 youtube.com，`top-level visits and external links` 访问外链未跳转。 | 共用 9 条域名样例。新访问、外链、刷新及后退执行顶层限制，允许页面的嵌入资源正常显示。 |
| 7.3（A05） | `a policy switch scans both windows` 规则变化后两个窗口中的原网址仍在。回归发现定时器和到期提醒同时触发会中止重复导航。 | 两个真实浏览器窗口中，ChatGPT 测试页保留，B 站与 YouTube 测试页原位重定向。核对后台视频播放时间推进，拦截后原播放器的执行环境销毁。按标签串行检查，避免重复导航。 |
| 7.4（A11） | `return stays locked across modes` 最初找不到站点和返回入口。离线时未使用的放行按钮到期后仍显示，解除后页面标题未更新。 | 拦截页展示站点、模式和时间。切换到仍受限的模式不能返回。放行到期收起按钮。解除后只有点击才加载原路径、查询和片段，已关闭标签不重开。另检查 860 和 320 像素宽度布局。 |
| 7.5（A07、A10、A14） | `testSiteRequestIsPinnedToOneRevisionAndGrantHasConfiguredDuration` 未收到目标，许可列表为空。浏览器 `unlock sends only this hostname` 缺少申请入口，随后复现放行到期未切离。 | 隔离时钟验证 3 和 5 分钟、切换模式拒绝旧请求。真实扩展 → YtivHost → 模拟日程客户端 → `testChromeUnlockPinsTheRequestedSite` 实际按住 31 秒后返回网页。另验证 www.youtube.com 的许可不覆盖 music.youtube.com。 |
| 7.6（A16） | `testChromeDisconnectGraceRecoveryAndTemporaryAccess` 超过 10 秒 Chrome 仍在前台，`reconnect accepts the new Mac's complete snapshot` 恢复连接后未收到新状态。 | 隔离前台和可控时钟核对 5 秒重连、9 秒仍可用、11 秒切离、临时放行与到期、重连恢复。无网站限制或 Chrome 未运行时不触发。浏览器重连后接受新客户端修订 0。修复和解锁入口已核对源码，未强制隐藏用户的 Chrome。 |
| 7.7（A17） | `offline worker wakes with the saved rules` 后台进程被终止后，唤起时漏拦新访问。 | 停止扩展后台进程再唤起，继续执行原规则，到期显示手动返回。另用 `Mac exit keeps restrictions until the original deadline` 结束真实测试客户端，按模拟日程完整等候 3 分钟后手动返回。 |
| 7.8 | `popup describes incognito and profile limits` 未显示同步与授权范围。`testCoverageReflectsSyncWithoutRestrictingUnfilteredChrome` 两种授权结果均为空。无痕授权后默认运行方式下只有拦截页网址，没有真正加载页面。 | 在独立浏览器切换无痕授权，核对未授权提示、第二个未安装配置可正常浏览、授权后无痕窗口加载拦截页并显示受限标题。Mac 设置页显示最近同步配置及覆盖说明。 |

- `xcrun swift test --package-path packages/FocusCore` 30 项通过。`npm --prefix extensions/chrome test` 7 项通过。`npm --prefix extensions/chrome run test:browser` 9 项通过。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 37 项通过，跳过可选真实日历检查。改用 `-scheme YtivUI` 10 项通过，需浏览器配合的 1 项单独运行。
- `npm --prefix extensions/chrome run test:mac` 通过两端联调。Xcode 界面测试进程不能直接接入端口，改由 Chrome 启动真实宿主，宿主使用本机临时副本规避外置盘加载延迟。`npm --prefix extensions/chrome run test:exit` 通过。
- Swift 格式严格检查、Prettier 3.9.10、TypeScript 严格编译、Git 差异检查通过。第 8 组真实日程联合验收未开始。

## 8. 本机联合验收

依赖以上全部组。按 PRD 原始判据记录测试环境、实际结果和未通过项，避免使用含重要未提交内容的标签页。

- [x] 8.1 从空配置创建日语面试模式，执行两段真实日程。核对菜单栏、Mac 应用、Chrome 三处在开始、休息和结束时一致（A01–A06、A11）。
- [x] 8.2 在重叠日程中修改配置、长按放行、切换模式并提前结束重复实例。核对唯一模式、放行期限和后续日程均正确（A07、A09、A10、A12–A15）。
- [x] 8.3 分别模拟睡眠、扩展断线、客户端退出和日历权限撤销。核对恢复路径、到期解除和无残留限制，汇总全部 18 个场景的验收结果（A08、A16–A18）。

**Phase 8 验证记录**

基线为 Phase 7 本地提交 `da9f8cb`。macOS 27.2、Apple Silicon、Xcode 26.2、Node.js 24、Chrome for Testing 156。只读访问名称唯一的 `test` 日历，没有创建、修改或删除日程。使用测试配置和本机宿主，网页由隔离浏览器中的本地测试内容提供，前台窗口使用 YtivTestPad。整机睡眠和隐私权限切换依照用户选择在隔离环境模拟。

8.1 先以两条真实的 EventKit 实例和原起止时刻检查策略。另用仅包含时长及休息间隔的回放输入，在 Debug 客户端观察菜单栏、前台应用和 Chrome。四个阶段分别占 12 秒实际时间，没有调整系统时钟。真实日历读取和界面加速回放分开验证，没有在用户日常桌面按原始墙钟时长连续执行。

| PRD | 范围和证据 | 实际结果 |
| --- | --- | --- |
| A01 | `testFullTagInTitleOrNotesIgnoringCase`、`testCalendarFallbackSkipsDisabledAndUnconfiguredProfiles`、`testTwoCalendarSessionsWithABreak` | 通过。日历名、标题及备注完整标签可触发，普通文字与长标签前缀不触发。 |
| A02 | `testCopyIsDisabledAndIndependent`、`testCreateAndDeleteCopy` | 通过。副本默认停用，网站名单独立，窗口中可启用并删除副本。 |
| A03 | `testTwoCalendarSessionsWithABreak`、`testCalendarPairInMenuAndForeground`、`calendar pair restricts existing tabs twice` | 通过。真实边界前、两段起止时刻均匹配。回放中倒计时出现两次，中间和最后恢复空闲。 |
| A04 | `testFocusStartsOverAnUnsavedDocument`、双段回放、`testFocusStartAndReactivationCutAwayOnlyRestrictedApp` | 通过。测试应用在开始和再次进入时被隐藏，未保存文字保留。允许及拒绝名单以应用标识核对，未操作私人微信或 Obsidian。 |
| A05 | `a policy switch scans both windows` | 通过。两个窗口的 ChatGPT 测试页保留，B 站和 YouTube 测试页原位重定向。验证实际播放的测试视频时间推进，重定向后原播放器执行环境销毁。 |
| A06 | `top-level visits and external links` 和域名共享样例 | 通过。新访问、外链、刷新和后退均受限制，允许页面的嵌入资源正常加载。 |
| A07 | `FocusExceptionTests`、`testChromeUnlockPinsTheRequestedSite` | 通过。空理由、点按、中断不放行。真实宿主联调长按 31 秒成功。默认 180 秒许可边界使用可控时钟。 |
| A08 | `testCalendarChangeRecomputesWithoutWaitingForTimer`、`testWakeAndRevocationReleaseBothForegroundAndChromeRules` | 通过。模拟取消和两次唤醒，按已流逝时间重算，过期放行清除，日程结束后两端解除。 |
| A09 | `testEarlierTaggedEventBeatsLaterCalendarWithoutMergingRules`、`testEarlyEndHandsOffToCoveredRulesWhileCalendarIsRefreshing` | 通过。只执行优先模式。提前结束立即恢复被覆盖的规则，等待日历查询期间不发布空闲。 |
| A10 | `testGlobalDurationAcrossModesAndStaleEndConfirmation`、`testSiteRequestIsPinnedToOneRevisionAndGrantHasConfiguredDuration` | 通过。两模式同用 5 分钟，计时从放行成功开始，修改全局时长不追溯。 |
| A11 | `return stays locked across modes`、双段回放 | 通过。仍受限时不能返回，休息和结束时均等点击才返回，关闭的标签没有重开。 |
| A12 | `testEqualMatchTypeUsesLaterStartThenProfileOrder` | 通过。同优先级按开始时间倒序，再按模式顺序，只选一个。 |
| A13 | `testEarlyFinishSkipsOnlyOneOccurrenceAndRestoresCoveredMode`、`testRuleEditsWaitForNextInstanceButEndTimeChangesImmediately` | 通过。重叠期间更改名单不影响本次，修改结束时间立即更新，下一实例采用新配置。 |
| A14 | `testShortOverrideInvalidatesHoldAndWebsiteRequestEvenBetweenSyncs`、`testActiveSessionGrantsAndInterruptedHoldsDoNotCrossOccurrences` | 通过。切换后清除许可和未完成长按，即便两次浏览器同步之间切走再切回也拒绝旧请求。 |
| A15 | `testEarlyEndNeedsAFullMinuteAndManualConfirmation`、`testEarlyFinishSkipsOnlyOneOccurrenceAndRestoresCoveredMode`、`testRecurringOccurrencesPreserveDetailsAndIdentity` | 通过。真实窗口等待 60 秒仍需确认。重复实例及被覆盖模式用隔离输入验证，跳过只影响本次。 |
| A16 | `testChromeDisconnectGraceRecoveryAndTemporaryAccess`、`testMissingExtensionDoesNotGetAnotherGracePeriodAtAdjacentBoundary`、`reconnect accepts the new Mac's complete snapshot` | 通过。5 秒内恢复与持续超过 10 秒分开验证。相邻专注不会刷新宽限期。Chrome 整应用切离用隔离前台测试，重连用独立真实浏览器。 |
| A17 | `Mac exit keeps restrictions until the original deadline`、`offline worker wakes with the saved rules` | 通过。仅终止测试客户端，等满模拟日程 3 分钟，到期后可手动返回。扩展后台重启恢复相同规则。 |
| A18 | `testAllDayAndCancelledNeverParticipate`、`testRevokingAndRestoringAccessStopsReadsAndReevaluates`、`testWakeAndRevocationReleaseBothForegroundAndChromeRules` | 通过。全天日程不触发。模拟撤权停止读取、移除拦截提示并向 Chrome 发送解除。重新授权提示核对了界面代码，未改动系统隐私选项。 |

**先失败后修复**

1. 双段回放起初 Mac 等不到当前模式，Chrome 等不到重定向。加入仅 Debug 可用的日程间隔回放。短日程结束后复跑曾因窗口滚动找不到两段，允许通过 `YTIV_PAIR_START` 显式固定同一查询窗口，仍只查询一个日历。没有有效数据时联合命令会失败。
2. 提前结束的延迟读取测试捕获到临时空闲、应用放行、浏览器缺少接替规则。保留可能接替的日程，在等待 EventKit 前先选出接替者。覆盖先开始及其后开始的低优先级日程两种情况。
3. 短时切走再返回时客户端修订号仍为 1，旧请求能再次唤起放行弹窗。以每次实际会话切换更新的计数识别变更，复跑后拒绝旧请求。
4. 未安装扩展时跨相邻边界重新获得宽限，延迟读取时出现规则空档。保留连续保护的原始断线起点，同时在查询前应用已知接替规则，撤权后重新授权仍能获得新的连接时间。

**复验命令与结果**

- `xcrun swift test --package-path packages/FocusCore` 30 项通过。扩展目录 `npm test` 7 项通过，`npm run test:browser` 9 项通过。
- `TEST_RUNNER_YTIV_TEST_CALENDAR=test xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 本轮全量 Mac 套件 42 项通过，另 1 项因日程查询窗口滚动跳过。使用原查询起点通过下面的双段流程单独复跑该项，43 项均获得通过结果。
- 在扩展目录设置 `YTIV_TEST_CALENDAR=test`，执行 `npm run test:calendar`。初次联调通过。修复后指定 `YTIV_PAIR_START` 为初次联调查询起点再跑，EventKit、XCUITest 和 Chrome 三端通过。该变量只影响验收测试。
- 使用相同 Xcode 命令改为 `-scheme YtivUI`，通过 `-only-testing:YtivUITests/类名/测试名` 选择 `AppInterceptionTests/testFocusStartsOverAnUnsavedDocument` 和 `ProfileWindowTests` 下的 `testBackgroundScheduleAndReopen`、`testCreateAndDeleteCopy`、`testEarlyEndNeedsAFullMinuteAndManualConfirmation`。4 项全部通过。另两项跨进程窗口测试由扩展脚本启动。
- 扩展目录 `npm run test:mac` 和 `npm run test:exit` 通过，分别验证真实长按和退出后独立到期。回放不修改日历，测试宿主仅注册在临时目录。
- Xcode Release 构建通过，产物中未找到 Debug 回放开关。改动的 Swift 文件经 `swift-format lint --strict` 检查，浏览器测试经 Prettier 3.9.10 检查，脚本通过 `bash -n`，Git 差异检查通过。

## 9. 本地打包与小范围分发

依赖第 8 组，依据[分发规格](specs/mac-distribution/spec.md)。沿用 TDD，分步验证发布产物、Mac 界面与系统交互和 Chrome 本机通信。仅在隔离目录进行安装测试。

- [x] 9.1 先测 Release 应用的图标、版本号、最低系统和双架构。再配置图标与发行元数据。
- [x] 9.2 先测应用包中存在可独立调用的 Universal 宿主及完整签名。再内置 YtivHost。
- [x] 9.3 先测首次注册、幂等修复、路径变化、冲突保护与移除。再自动管理当前用户的本机宿主注册。
- [x] 9.4 先测内置扩展可完整导出、按版本升级且不覆盖个人数据。再实现固定路径导出与更新提示。
- [x] 9.5 先测首次安装引导、跳过及再次打开。再提供日历授权、手动加载、集成维护与覆盖说明。
- [x] 9.6 先测 DMG 挂载后的应用和 Applications 快捷方式、版本和签名。再实现自动化构建与打包。
- [x] 9.7 先测新装、覆盖升级、保留配置、卸载及实际浏览器连接。再补齐安装说明并在临时目录验收。
- [x] 9.8 先验证旧校验器是否拒绝临时签名，再给分发包中的宿主和主程序使用固定自签名证书，交叉核验两个版本的身份要求。
- [ ] 9.9 在隔离账号覆盖升级，确认钥匙串与日历权限的实际提示，区分旧临时签名迁移和两次同证书安装。

**9.8 固定签名验证**

- 对旧的临时签名产物运行 `bash apps/macos/scripts/verify-release.sh "$app"`，原脚本错误接受。改为校验固定证书指纹和各自的签名标识后，旧包因身份不匹配被拒绝。未改变系统信任设置。
- 通过 `bash apps/macos/scripts/package.sh` 在隔离构建目录生成 0.8.1 的两个本地测试版本，构建号 1 和 2。各自通过扩展 17 项测试、镜像只读挂载及 SHA-256 校验。两份镜像的主程序和宿主代码哈希均已改变。用 `codesign -d -r-` 取得各自身份要求，再以 `codesign --verify --strict --all-architectures -R="$requirement"` 双向核验，两种架构均通过。使用其他证书指纹验证时被拒绝。
- `node --test .github/tests/draft.test.mjs` 的 `create only a draft with four assets, correct channel and installation notes` 首次缺少固定自签名说明。更新草稿说明后 `npm --prefix .github test` 通过 28 项。未发布测试版本，未在托管执行器导入私钥。

**Phase 9 验证记录**

基于本地提交 `439dfc6`，采用 Xcode 26.2、XcodeGen 2.44.1、Node.js 24 与 Chrome for Testing。在临时用户目录验收，没有向真实 Chrome 配置安装扩展或移除用户正在运行的 Debug 实例。

| 任务 | 先测到的失败 | 验证结果 |
| --- | --- | --- |
| 9.1 | `verify-release.sh` 从旧产物读不到 CFBundleIconFile，仅设置生成属性仍缺失。 | 补充 Info.plist 和多分辨率图标。主程序为 0.1.0，构建号 1，最低 macOS 14.0。 |
| 9.2 | Release 检查找不到内置的 YtivHost。 | 应用和 Contents/Helpers/YtivHost 均含 x86_64、arm64，实际签名均为 adhoc，严格签名检查通过。 |
| 9.3 | `testLaunchRegistersEmbeddedHostAndRepairsMissingRegistration` 首次未注册，移动后注册报冲突，替换的符号链接仍被移除。 | 首装、重复启动、迁移、缺失修复、外部文件与符号链接保护、持久停用均通过。 |
| 9.4 | 发布包缺少扩展清单，安装后 worker.js 不存在。注册失败留下孤立目录，Finder 元数据阻止升级。 | 自动导出完整扩展。不同版本和同版本不同内容可更新，保留设置，更新后提示重新加载，外部修改拒绝覆盖。 |
| 9.5 | 首次窗口没有「稍后再说」，扩展升级未重新提示。 | `testFirstLaunchOffersBrowserSetupAndRemembersRemoval`、`testWelcomeOpensCalendarSettingsWithoutPromptingForAccess` 通过。引导可跳过或重开，卸载后不会擅自重装。 |
| 9.6 | `verify-dmg.sh` 无可用 DMG。 | `bash apps/macos/scripts/package.sh` 从干净构建目录打包，挂载检查应用、说明、Applications 链接和内置资源，SHA-256 校验通过。 |
| 9.7 | 开发版抢答宿主握手。加强安装测试后，在正式版启动前意外收到 35 字节回复。 | 分离开发和发行通信端口。临时 HOME 下从镜像复制安装并替换，验证启动前不可达、启动后同步、退出后断连。升级修复丢失文件并保留设置。 |

- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination "platform=macOS,arch=arm64" -derivedDataPath apps/macos/build test` 在本机临时源码副本中通过 48 项，跳过 2 项真实日历测试。外置盘访问导致旧测试卡住，改用临时副本后核对改动及新增文件逐字节相同。
- 同命令使用 `YtivUI`，两个安装窗口测试、已有设置和菜单栏回归共 4 项通过。扩展 `npm test` 7 项，`npm run test:browser` 9 项，`npm run test:distribution` 安装联调通过。
- Swift 格式、Prettier、Shell 语法、Git 差异及 OpenSpec 严格校验通过。产物为 `apps/macos/build/distribution/Ytiv-0.1.0.dmg` 及同名校验文件。
- 未在 Intel 实机或收件人带下载隔离标记的 Mac 上运行。未使用 Developer ID、Apple 公证、上架或自动更新，Chrome 扩展仍需手动加载。
