# Tasks

按[设计](design.md)执行。场景编号对应[连接](specs/calendar-connections/spec.md)和[事件](specs/cloud-calendar-events/spec.md)。第 1 组先建立离线入口，第 2 组提供连接基础，第 3–5 组逐个打通来源，第 6–7 组接入调度与界面，第 8 组联合验收。

每个「先测」任务只推进一个行为。通过公开入口写测试并运行，确认因目标行为缺失而失败，再按该项描述做最小实现。复跑同一测试和相关回归，记录测试名、命令、首次失败原因和通过结果后再勾选。输入变体逐例循环，环境错误不算有效失败。只替换 HTTP、浏览器、时钟、钥匙串和系统权限等外部边界。

## 1. 离线测试与升级基线

- [x] 1.1 按[接口样例](provider-contracts.md)在 `fixtures/` 建立三套合成 JSON 和独立预期，接入 YtivTests。检查各文件能加载，默认测试阻止真实外网，无账号、客户端和系统日历权限也能运行。
- [x] 1.2 先测旧配置启动后原模式与 Apple 开关不变且无云端请求，再实现单一来源配置与旧开关的一次性迁移（C01）。
- [x] 1.3 先测保存同一账号两个同名资源中的一个并重启后只恢复所选 ID，再实现按连接持久化资源选择（C04）。
- [x] 1.4 先测读取入口收到跨日进行中、窗口两端相切和倒置区间时只返回进行中项，再实现统一窗口相交判断（E05）。
- [x] 1.5 先测同一资源重复返回同键只保留一次、同一账号的不同日历同键互不覆盖，再实现实例键隔离和去重（C04）。

## 2. 授权与凭据

- [x] 2.1 先测从连接入口取消、超时或返回错误会话时不换码且能重新发起，再实现一次性浏览器授权会话与清理（C09）。
- [x] 2.2 先测连接成功后重启可恢复凭据且磁盘普通配置找不到令牌，再接入按连接隔离的 Keychain 存取（C06）。
- [x] 2.3 先测同账号两次并发读取遇到过期令牌只刷新一次，新令牌下次可用，再实现刷新合并和令牌轮换（C07）。
- [x] 2.4 先测明确拒绝刷新后停止重试并要求重连，重新授权换账号时不沿用旧账号选择，再实现失效处理（C07）。
- [x] 2.5 先测主动断开后只移除指定连接，删除失败可重试，断开非当前来源不影响当前专注，再实现按连接清理（C05、C12）。
- [x] 2.6 先测携带凭据的请求遇跨域重定向不向新主机发请求，再限制会话目标并关闭持久缓存（C06）。
- [x] 2.7 在 Mac 开发说明列出两种桌面应用注册方式、回调、测试用户、最小权限和本地配置入口。对照实际构建配置核验示例，确认无真实令牌或服务端机密。

## 第 1、2 组验证记录

以下命令从仓库根目录执行。红测在测试命令末尾追加 `-only-testing:YtivTests/<测试类>`，用同一入口复测，再运行完整 Ytiv 方案。Xcode 26.2、XcodeGen 2.44.1、Apple Silicon。构建缓存受限的首次运行不计为红测。

```sh
(cd apps/macos && xcodegen generate)
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never test
xcrun swift test --package-path packages/FocusCore
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never test -only-testing:YtivUITests/ProfileWindowTests/testGrantedCalendarMatchesIdleStatusAfterDone -only-testing:YtivUITests/ProfileWindowTests/testSettingsExposeSchedulingPermissionChromeAndLoginControls -only-testing:YtivUITests/ProfileWindowTests/testWelcomeOpensCalendarSettingsWithoutPromptingForAccess
```

| 任务 | 测试名及首次失败 | 复验结果 |
| --- | --- | --- |
| 1.1 | 夹具检查 `CloudCalendarTests.testOfflineFixtures`，外网隔离检查 `CalendarHTTPTests.testDefaultTransportIsOfflineInUnitTests` | 四份文件可读，三家原始实例 ID 与独立预期一致。测试环境默认阻止外网。各家字段解析留给第 3–5 组 |
| 1.2 | `testMigratesApplePreferenceOnceWithoutChangingProfiles` 重开后旧开关覆盖新值 | 原模式字节未变，旧值只导入一次。`testCorruptSelectionNeverFallsBackToLegacyAppleSwitch` 验证损坏文件保留且暂停 |
| 1.3 | `testRestoresSelectedResourceByID` 重启后所选资源为空 | 同名日历只恢复被选中的 ID。`testSwitchingBackPreservesAuthorizationAndResourceSelection` 验证保留另一来源授权 |
| 1.4 | `testWindowIncludesOnlyOverlappingIntervals` 包含相切、空和倒置区间 | 只保留跨日进行中事件 |
| 1.5 | `testOccurrenceIDsAreScopedToResourceAndDeduplicated` 同键重复返回且不同资源冲突 | 重复项计一次，改期保留身份，不同资源互不覆盖 |
| 2.1 | `CalendarAuthorizationTests.testFailedSessionsNeverExchangeAndAllowRetry` 未校验会话且未释放浏览器。`testLoopbackCallbackClosesListenerBeforeExchange` 未收到本机回调 | 取消、超时和错误状态均不换码，可重试，重复回调只换码一次。真实回环端口关闭，任务取消释放监听 |
| 2.2 | `CalendarCredentialTests.testIsolatedKeychainRestoresTokensOutsideConfiguration` 重建存储后读到空值 | 用随机测试服务名在系统钥匙串写入、读取和移除合成凭据，普通文件无令牌 |
| 2.3 | `testConcurrentAccessRefreshesOnceAndPersistsRotation` 两个调用均返回过期值。`testInvalidRefreshCannotOverwriteStoredCredential` 空令牌覆盖旧记录 | 只续期一次，轮换持久化，未返回新刷新令牌时保留旧值，坏响应不覆盖 |
| 2.4 | `testRejectedRefreshRequiresReauthorizationEvenAfterRestart` 拒绝后仍重试。`testReauthorizingDifferentAccountRequiresFreshSelection` 复用旧账号 ID 与选择 | 明确拒绝后重启也不重试，换账号后采用独立选择 |
| 2.5 | `testDisconnectIsScopedAndPendingCleanupSurvivesRestart` 删除失败后仍能选中该连接，待清理记录为空 | 先移除指定连接，重启可重试，其他来源不受影响。断开当前来源同时关闭联动 |
| 2.6 | `CalendarHTTPTests.testRejectsCrossOriginRedirectWithoutContactingDestination` 触发第二个域名的测试处理器 | 拒绝重定向及不可信目标，使用无持久缓存会话。HTTP 替身模拟重定向和响应结束，无外网调用 |
| 2.7 | `testDesktopClientConfiguration` 在构建产物中找不到客户端 ID 键 | 使用 [Mac 开发说明](../../../apps/macos/README.md) 中两个示例构建变量运行授权测试，再以 `plutil -extract` 核对两项替换结果。空配置构建也通过 |

最终回归包括 21 个新增测试。Ytiv 单元测试共 75 项，73 通过、2 项真实 Apple 日历检查未配置测试日历而跳过。FocusCore 30 项通过，选定 3 项 YtivUI 设置页回归通过。授权测试使用合成回调和凭据，没有访问真实第三方账号。实际提供商换码、日程接口及来源切换界面尚未接入。

## 3. Google Calendar

- [x] 3.1 先测连接 Google 时授权 URL 只申请日历列表和事件只读范围，合法回调可换码，再接入桌面 PKCE 与环回回调（C01）。
- [x] 3.2 先测日历目录两页含同名项和自定义名称时保留各自 ID 并优先显示自定义名称，再接入 `calendarList.list` 和翻页（C04）。
- [x] 3.3 先测只向所选日历发起带窗口和展开参数的请求，空首页有令牌时仍读到第二页，再实现 `events.list` 查询（E06）。
- [x] 3.4 先测改期实例保留原键且仅在新时段生效，全天、取消、未指定结束时间项均不触发，再实现 Google 实例映射（E01）。
- [x] 3.5 先测 HTML 描述中可见 #jp 命中、链接属性和脚本里的标签不命中且无外部加载，再实现安全的可见文本提取（E01）。
- [x] 3.6 在使用说明记录 Google 网页授权、选择日历和撤权步骤，核对权限名称和来源替换提示。

## 4. Outlook 日历

- [x] 4.1 先测 Microsoft 桌面授权以委托方式请求 `Calendars.Read` 和 `offline_access`，合法回调可换码，再接入该提供商的 PKCE 流程（C01）。
- [x] 4.2 先测目录入口可选第二页的非默认日历，随后只查询该 ID 的 `calendarView`，再接入 Graph 目录与窗口请求（E02）。
- [x] 4.3 先测续页保留时区和标识请求头并原样使用合法下一页地址，异域地址被拒绝，再实现 Graph 续页校验（E06）。
- [x] 4.4 先测七位小数 UTC 时间的重复例外改期后身份稳定，系列主项、全天和取消项不触发，再映射 Graph 实例（E02）。
- [x] 4.5 先测预览中没有而正文末尾含 #JP 时可命中，正文受限时仍按名称匹配，再接入文本与 HTML 正文读取（E02）。
- [x] 4.6 在使用说明记录 Microsoft 账号类型、正文读取理由及组织拒绝授权时的处理，核对无写权限要求。

## 5. Notion Calendar 数据库条目

- [x] 5.1 先测输入令牌和数据库 ID 后可选多个子数据源及各自的日期列，再接入只读连接、数据库目录和属性发现（C02）。
- [x] 5.2 先测 403、404 与无效令牌分别提示读取权限、共享或 ID、重新连接，再实现错误分类（C03、C07）。
- [x] 5.3 先测请求使用选定数据源 ID、固定版本和显式属性列表，第二页的跨日条目可见，再实现只读查询与游标分页（E03、E06）。
- [x] 5.4 先测日期范围按偏移或 IANA 时区转换，缺结束时间、纯日期、时间歧义、空值和回收站页面不产生实例，再实现日期映射（E03、E05）。
- [x] 5.5 先测所选备注两段文字拼出 #jp，未选列相同文字不命中，再按属性 ID 读取并拼接标题与备注（E03）。
- [x] 5.6 先测改名后仍可读取、删除或改类型后提示重选，再实现映射复核（E04）。
- [x] 5.7 先测末页 `has_more=false` 但任一页标记 `incomplete` 时失败并提示缩小数据源，再实现截断检测（E06）。
- [x] 5.8 在使用说明演示只读内部连接、共享数据库、属性选择和撤销，检查明确写出聚合视图、单时刻提醒与查询上限的限制。

## 第 3–5 组验证记录

以 `de3d123` 为基线。每个行为先单独运行失败测试，再复跑 `ProviderTests`。HTTP 与系统浏览器使用替身，钥匙串使用隔离的合成凭据。真实账号联调留在第 8 组。

| 任务 | 测试与首次失败 | 复验结果 |
| --- | --- | --- |
| 3.1 | `testGoogleConsentAndCodeExchange` 未发起授权 | 两个只读范围、PKCE、回调地址、换码与续期通过 |
| 3.2 | `testGoogleCalendarDirectory` 返回空目录 | 同名不同 ID、自定义名称、两页目录通过 |
| 3.3 | `testGoogleEmptyPageAndSelectedCalendar` 未读取第二页 | 指定日历、七天窗口、展开和空页续读通过 |
| 3.4 | `testGoogleMovedOccurrenceAndExcludedRecords` 多返回一条且改期丢失身份 | 同一实例改期保留标识，全天、取消、未指定结束项被排除 |
| 3.5 | `testGoogleDescriptionMatchesOnlyVisibleText` 含脚本和属性，`testHiddenMarkupCannotTriggerTags` 含隐藏文本 | 本机解析 HTML，去除脚本、属性与显式隐藏内容 |
| 3.6 | 核对 Mac 说明 | 已记录浏览器授权、勾选、切回与撤权 |
| 4.1 | `testOutlookConsentAndRefresh` 未发起授权 | 公共客户端、委托权限、换码和令牌轮换通过 |
| 4.2 | `testOutlookDirectoryAndNonDefaultWindow` 缺少第二页日历 | 按非默认日历 ID 请求 calendarView |
| 4.3 | `testOutlookPaginationPreservesHeadersAndRejectsOtherOrigins` 遗漏事件续页和首选项 | 原样续页、UTC、不可变 ID 和异域拒绝通过 |
| 4.4 | `testOutlookExceptionIdentityAndFiltering` 四条均被纳入 | 改期例外身份、七位小数和主记录过滤通过 |
| 4.5 | `testOutlookFullBodyAndRedactedContent` 备注为空 | 读取文本与 HTML 正文，受限时保留日历名 |
| 4.6 | 核对 Mac 说明 | 已记录账号类型、正文读取理由、组织审批与授权管理 |
| 5.1 | `testNotionDiscoversDataSourcesAndTypedProperties` 未发现子数据源 | 可按 ID 选择数据源、日期和可选富文本备注 |
| 5.2 | `testNotionPermissionFailuresAreActionable` 仅返回 HTTP 状态 | 区分 401、403、404，分别提示令牌、内容权限、共享或 ID |
| 5.3 | `testNotionQueryPaginatesAndKeepsOngoingRanges` 未读到跨日条目 | 固定版本、显式属性、非空日期过滤和游标分页通过 |
| 5.4 | `testNotionSkipsInvalidDatesAndTrashedPages` 带偏移时间未识别 | 正确处理偏移和 IANA 时区，排除回收站、空日期、纯日期、无结束和夏令时歧义 |
| 5.5 | `testNotionUsesOnlySelectedRichTextAndTitle` 缺少分段备注 | 只拼接所选属性，不请求未选备注 |
| 5.6 | `testNotionRenameKeepsMappingAndMissingColumnsRequireSelection` 删列后仍然查询 | 改名沿用原 ID，删列、改类型或漏回日期属性要求重新选择 |
| 5.7 | `testNotionRejectsTruncatedOrLoopingPages` 接受截断结果 | 不完整标记和循环游标均拒绝发布 |
| 5.8 | 核对 Mac 说明 | 已记录共享、令牌、字段、单时刻限制、聚合视图与查询上限 |

`testConnectionThroughSelectionAndReadingUsesOnlySavedSource` 初次无法建立连接，最终三方输入与独立预期一致，切回复用已保存的 Google 凭据。`testRuntimeReadsSelectedCloudWithoutApplePermission` 从空结果到正确显示候选名称并触发模式。`testCloudSetupDoesNotChangeSourceOnCancel` 从缺少入口到取消保持原选择。基础连接界面和现有调度器已接通，第 6、7 组完整的刷新策略、故障恢复与交互验收未勾选。

为避免测试应用访问外接盘，JSON 夹具改由 YtivTests 资源包加载。在内置盘临时副本执行以下命令，核实改动的 22 个源码、测试和工程文件与工作区逐字节相同。单元测试共 99 项，97 通过（含 24 项 ProviderTests），2 项真实 Apple 日历测试未配置而跳过。5 项界面测试通过。Swift 格式检查及 Git 空白检查通过。

```sh
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath build -collect-test-diagnostics never test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath build -collect-test-diagnostics never test -only-testing:YtivUITests/ProfileWindowTests/testCloudSetupDoesNotChangeSourceOnCancel -only-testing:YtivUITests/ProfileWindowTests/testSettingsExposeSchedulingPermissionChromeAndLoginControls -only-testing:YtivUITests/ProfileWindowTests/testGrantedCalendarMatchesIdleStatusAfterDone -only-testing:YtivUITests/ProfileWindowTests/testWelcomeOpensCalendarSettingsWithoutPromptingForAccess -only-testing:YtivUITests/ProfileWindowTests/testPickExistingCalendarsAndEditSelection
```

## 6. 切换来源与刷新

- [x] 6.1 先测 Apple 切至 Google 后不再读取 Apple 或响应其通知，Apple 权限不影响 Google，重启只调度 Google，再实现唯一来源选择和读取入口（C01、C08）。
- [x] 6.2 先测取消授权、选取失败或保存失败时原专注继续且候选不读取日程，再实现确认前验证、仅清理未提交的新配置及一次性保存（C09）。
- [x] 6.3 先测切换、关闭或断开后旧任务、重试和迟到结果不能恢复旧日程，切回同一平台也不能接收旧回调，再实现取消与请求版本检查（C05、C08、C10）。
- [x] 6.4 先测替换后原应用和网站限制解除，同标识新日程不继承旧放行、长按、规则快照或跳过状态，再实现切换时重置并仅按新来源重算（C08、C10）。
- [x] 6.5 先测当前来源撤权立即解除，完整空集清空旧日程，分页失败不发布部分结果，均不切换来源，再实现结果分类与重连入口（C07、E06、E08）。
- [x] 6.6 先测启动、唤醒、改时、切换时区、手动刷新和五分钟到期只更新当前来源，网络挂起时已知边界仍按时切换，再分离刷新与本机计时（E07）。
- [x] 6.7 先测限流 403、429、超时和服务故障按设计退避，手动刷新不绕过限流，再实现超时和重试（E09）。
- [x] 6.8 先测 E09 断网和睡眠跨过期限后 Mac 与 Chrome 均按较早截止解除，切换来源立即结束旧保留期，再接入过期清理和安全截止（C08、E09）。
- [x] 6.9 先测 Google → Outlook → 重启 → Google 复用授权和原日历选择，未选来源无后台读取或续期，再实现各来源独立保存和单选恢复（C10）。
- [x] 6.10 先测切回时过期令牌可静默续期，授权明确失效且无法续期才提示重连，断网或取消保留原专注与已保存连接，再实现切换前授权检查（C09、C11）。
- [x] 6.11 先测切走后迟到的令牌轮换只更新对应有效连接，不恢复旧调度也不重建已断开的连接，再校验连接和凭据版本（C10、C12）。
- [x] 6.12 更新说明，按 C08、C10、C11、C12 和 E09 核对单选、授权复用、主动断开及故障提示。

## 7. 设置、模式与隐私

- [x] 7.1 先测「设置与连接」只有一个来源单选项和一个联动开关，缺注册配置仅禁用对应选项，再接入 Apple、Google、Outlook、Notion 选择与确认（C01、C02、C08）。
- [x] 7.2 先测关闭联动或切换后保留各来源授权和选择，只有主动断开才移除对应连接，模式不变，再接入当前来源的资源、字段与连接管理（C04、C05、C10）。
- [x] 7.3 先测模式编辑器仅展示当前来源名称，同账号同名合并，手输保留，选云端时不触发 Apple 授权或检查，再限定名称列表和只读检查入口（C04、C08）。
- [x] 7.4 先测资源改名时更新候选并提示检查原规则，旧模式不被改写，再接入目录变更提示（C04）。
- [x] 7.5 先测空集、失败和撤权显示不同状态，可见最近成功时间、临时截止及刷新或修复操作，再接入当前来源状态反馈（C03、C07、E08、E09）。
- [x] 7.6 先测含敏感标记的响应及错误不会进入文件、诊断或 Chrome 报文，捕获的请求无日程写入，再收紧输出和请求范围（C06）。
- [x] 7.7 更新根 README 的新旧版本行为、启用与回退步骤，检查无云端配置时仍可按旧流程使用 Apple 和单日历只读检查。

## 第 6、7 组验证记录

基线 `fb321ff`。前几组已有部分基础接线，对已经通过的行为补充回归覆盖。下表列出实际失败和复验结果。测试在内置盘隔离副本运行，使用合成服务响应、隔离钥匙串及可控时钟。分步验证使用 `-only-testing:YtivTests/<测试类或测试方法>`，构建错误不计入行为失败。

| 任务 | 测试名或检查 | 失败与通过结果 |
| --- | --- | --- |
| 6.1 | `testRuntimeReadsSelectedCloudWithoutApplePermission`、`testCloudIgnoresEventKitNoticesButRespondsToWake` | 已有单来源读取通过。云端不响应 EventKit，唤醒、改时、换时区均刷新 |
| 6.2 | `testCancelledOrInvalidSelectionKeepsActiveChoiceAndCredentials` | 无效资源、取消及写入失败未改变原来源或凭据，候选仅发现目录 |
| 6.3 | `testDisabledThenReenabledInvalidatesOldInputEvenForSameSource`、`testStaleCloudResultAfterSwitchBackCannotRestoreSession` | 初次关闭再启用没有使旧读取失效。修正后每次切换都更新版本，拒绝迟到结果 |
| 6.4 | `testSwitchImmediatelyClearsRulesAndPendingException` | 沿用切换清理，复验应用、Chrome、临时放行、长按和旧快照清空 |
| 6.5 | `testEmptyIsSuccessAndRevocationImmediatelyDropsRestrictions`、`testMissingCalendarDoesNotDiscardAnotherSelectedCalendar` | 原先撤权后重试、丢失一个资源就放弃全部。现已区分完整空集、失权和不完整结果，其他可读资源仍有效 |
| 6.6 | `testCloudBoundaryDuringSlowReadUsesKnownEventsWithoutRestartingIO` | 原先五分钟轮询挂起时仍停在第一条。后续已知日程可连续切换、进入空档和重新开始，无额外网络请求 |
| 6.7 | `testManualRefreshRespectsBackoffAndRecoveryResetsIt`、`testGoogleRateLimitDiffersFromRevokedPermission`、`testExpiredPageBudgetCannotSendAnotherPage`、`testCatalogAndSwitchBackRespectConnectionRateLimit` | 原先手动刷新、切回、分页可绕过等待。现区分限流与拒绝、遵守 Retry-After、限制分页总耗时，成功后重置退避 |
| 6.8 | `testOfflineRetentionExpiresWithChromeAndNeverStartsStaleEvents`、`testClockCorrectionCannotExtendOfflineDeadline`、`testExpiryDuringSlowPollStillReleasesAtOriginalEnd` | 初次 Mac 立即解除而 Chrome 保留一小时。现两端均受实际结束与十分钟期限约束，改时不延长，旧实例不能复活 |
| 6.9 | `testRestartAndSwitchBackRefreshesOnlySelectedAccount` | 重启只读取 Outlook，切回 Google 后才静默续期并复用原选择 |
| 6.10 | `testSavedConnectionRevalidatesOnceAfter401WithoutReplacingOriginalOnFailure` | 初次 401 直接要求重连。现最多续期重放一次，再次拒绝保留原选择 |
| 6.11 | `testLateRefreshCanRotateOnlyTheStillSavedCredential` | 初次旧调用者收到新令牌。现仅更新仍存在的对应连接，不交付过期请求，不恢复已断开凭据 |
| 6.12 | Mac 与根 README | 对照授权切换、独立断开、刷新和异常截止说明 |
| 7.1 | `testCloudSetupDoesNotChangeSourceOnCancel` | 缺客户端 ID 时初次按钮仍可用。现仅禁用相应新连接，其他入口和取消正常 |
| 7.2 | `testManageSavedCalendarsWithoutReauthorization`、`testDisconnectIsScopedAndPendingCleanupSurvivesRestart` | 原先无法编辑已保存连接。现更改选择保留连接 ID 和令牌，可单独断开 |
| 7.3–7.4 | `testDirectoryRenameUpdatesCandidatesWithoutChangingRules`、`testPickExistingCalendarsAndEditSelection` | 初次同名重复且无改名提示。现仅列当前已选资源，保留手输和旧模式，提示检查旧名称 |
| 7.5 | `testStatusSeparatesEmptyFailureAndReconnectWithoutErasingLastSuccess` | 初次无法区分状态。现分别显示空集、失败和重连，保留最近成功时间，提供刷新、重试时间及离线截止 |
| 7.6 | `testSensitiveValuesNeverReachConfigurationDiagnosticsOrChrome`、`testCalendarWritesAreRejectedBeforeTransport`、`testEveryReadOnlyProviderRouteIsAllowed` | 初次写请求到达测试传输层。现仅允许读取、Notion 查询和令牌请求，配置、错误提示及 Chrome 报文没有测试敏感标记 |
| 7.7 | 根 README 和 Apple 设置回归 | 核对升级、故障恢复、旧版开关和回退，保留 Apple 单日历只读检查 |

```sh
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath build -collect-test-diagnostics never test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath build -collect-test-diagnostics never test -only-testing:YtivUITests/ProfileWindowTests/testCloudSetupDoesNotChangeSourceOnCancel -only-testing:YtivUITests/ProfileWindowTests/testSettingsExposeSchedulingPermissionChromeAndLoginControls -only-testing:YtivUITests/ProfileWindowTests/testGrantedCalendarMatchesIdleStatusAfterDone -only-testing:YtivUITests/ProfileWindowTests/testWelcomeOpensCalendarSettingsWithoutPromptingForAccess -only-testing:YtivUITests/ProfileWindowTests/testPickExistingCalendarsAndEditSelection -only-testing:YtivUITests/ProfileWindowTests/testCalendarPickerExplainsEmptyList -only-testing:YtivUITests/ProfileWindowTests/testCalendarPickerWithoutPermissionKeepsManualEntryAvailable
xcrun swift test --package-path packages/FocusCore
npm --prefix extensions/chrome test
```

最终回归 166 项通过。Ytiv 单元测试 124 项中 122 通过，2 项真实 Apple 日历测试按配置跳过。另有 7 项选定界面测试、30 项 FocusCore 测试和 7 项 Chrome 扩展单元测试通过。未执行真实云端账号、真实断网睡眠和完整浏览器联合验收。

## 8. 联合验收

2026-12-19 完成自动验收。按最终用例结果计 195 项通过，2 项需真实 Apple 日历的测试跳过。首轮 1 项界面超时，原用例独立复跑通过。详见[验收报告及复跑命令](acceptance.md)和[脱敏执行清单](automated-results.json)。8.2–8.5 已验证其中的离线场景，缺真实测试账号和注册条件，按约定不勾选。

- [x] 8.1 按[仓库测试说明](../../../README.md)运行 SwiftPM、Ytiv、YtivUI 与 Chrome 测试。隔离账号和外网，复验三份样例统一时间、同一来源内的日程优先级、提前结束、掉线和原 Apple 场景，记录命令及结果。
- [ ] 8.2 用 Google 测试账号在网页创建专用重复日程，授权后核对改期、取消、撤权与只读性。记录脱敏结果，确认无需 Google 日历客户端。
- [ ] 8.3 用 Outlook 网页端非默认日历核对授权、正文标签、例外实例、撤权和只读性，记录测试账号类型及脱敏结果。
- [ ] 8.4 用 Notion 网页端共享测试数据库，核对多列映射、定时范围、单时刻跳过、撤销共享及只读性，记录脱敏结果。
- [ ] 8.5 在隔离配置中依次切换 Apple → Google → Outlook → Notion → Apple → Google。每次重启或唤醒都只读取所选来源，切回有效连接无需交互授权。核对取消切换、旧回调、Chrome 截止、单独断开和旧模式保留。缺真实账号或注册条件的验收保持未勾选。
