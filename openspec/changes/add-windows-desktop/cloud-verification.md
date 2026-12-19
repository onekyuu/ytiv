# Windows 云端日程验证

在 apps/windows 下使用用户 SDK 10.0.405。下列每项红灯命令为 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter 方法名 --logger "console;verbosity=normal"`，绿灯去掉 --filter 及方法名，均包含原例和离线回归。合成响应和隔离目录，不访问真实账号。

## 4.1 当前用户保护

ProtectedPerConnectionAndUser 首次重建后读到空数组，接入 CurrentUser DPAPI 后 25/25。验证不同连接熵、删除隔离及全目录含配置与备份无明文。另设 YTIV_EXPORT_TEST_BLOB 到测试 bin 下的 foreign.bin，运行 `dotnet test tests/Ytiv.Offline.Tests --no-build --filter ProtectedPerConnectionAndUser` 1/1。同机另一 SID 的沙箱用户可读取文件，使用测试中 other 的 ToByteArray() 与相同 CurrentUser 调用 ProtectedData.Unprotect 抛出 CryptographicException。此用户配置未加载，不能代表另一完整交互登录环境。仅导出随机测试密文。

## 4.2 Google 桌面授权

GoogleBrowserChecksScopeAndCallback 首次错误 state 未抛异常。加入随机回环端口、state、PKCE 及两项只读 scope，真实本地 HTTP 回调配合模拟浏览器与换码端点，取消和错回调不换码，成功凭据只在内存。26/26。

## 4.3 Google 读取

GoogleExpandedPagesKeepOriginalIdentity 首次目录为空。使用 google.json 和额外空页、改期、取消、全天及无明确结束项，验证 reader、显示名、所选 ID、续页、可见备注及改期前后身份，27/27。

## 4.4 Microsoft 授权

MicrosoftBrowserThenSilentRenewal 首次没有访问令牌。MSAL.NET 4.94.0 使用测试 Web UI 及离线 HTTP，检查 localhost、Calendars.Read 与 offline_access、DPAPI 往返后的缓存静默续期及 invalid_grant 重连信号，仅交互一次。28/28。真实系统浏览器与个人、组织账号待验。

## 4.5 Outlook 读取

OutlookExceptionKeepsTailAndUtc 首次目录抛出 NotSupportedException。用 outlook.json 派生非默认日历例外，验证七位小数、完整正文尾部、每页 Prefer、续页原参数和外域拒绝。29/29。

## 4.6 Notion 绑定

NotionSelectsSchemaByStableIds 首次数据库目录不受支持。验证多数据源只 GET 所选结构，按类型及 ID 保留改名、删除后拒绝自动替换。30/30。

## 4.7 Notion 页面

NotionExplicitColumnsRejectIncompletePages 首次查询不受支持。基于 notion.json 验证跨日、纯日期、缺结束、回收站、分段备注、显式列、版本、非空过滤、游标和 incomplete 拒收。31/31。

## 4.8 统一时间

SharedIntervalsRejectAmbiguousTimesAndBoundaries 与 SharedIntervalsSkipInvalidZones 首次边界多收，回拨误收，未知、空时区及跳时抛异常。复用三份原样 JSON 和 expected.json，校验实例、标题、备注、绝对起止和排他窗口边界，显式偏移优先，无偏移仅按有效无歧义时区。36/36。

## 4.9 单选和重启

SelectionSurvivesDisabledRestartAndDisconnect 首次重启来源为 null。CalendarControlsOfferSingleSourceAndNameSuggestions 首次找不到选择控件（设置 YTIV_INTERACTIVE_TESTS=1 后运行 `dotnet test tests/Ytiv.Interactive.Tests --filter CalendarControlsOffer`）。加入带独立版本的连接元数据，与联动开关在同一 JSON 原子保存，凭据另存。相同名称仍按资源 ID 保留，名称候选去重，支持手填。离线 37/37，去掉过滤器后隔离 WPF 21/21。授权操作接线见后续切换验证。

## 4.10 刷新

PollWakeManualAndLatePages 首次启动无专注。用 google.json、可控时钟和延迟响应验证启动、五分钟、唤醒、手动、改时、当前资源七天窗口、循环游标拒收、完整空集和旧请求丢弃。38/38。

## 4.11 限流与有效期

ThrottleOfflineAndMonotonicExpiry 首次手动刷新多发一次请求（3 而非 2）。验证 Retry-After、自第 30 秒起指数退避、只延续当前实例、时钟回拨仍在十分钟失效及上次成功时间。39/39。

## 4.12 失效和断开

RevokeReconnectAndDisconnectOnlyOne 首次断开非当前来源仍可读取其凭据。验证非当前单独删除，当前 401 最多续期重放一次，持续失败解除、提示重连且不改来源，新连接替换旧凭据，断开当前关闭联动。40/40。

## 4.13 切换与复用

SwitchRestartAndReturnClearsOldFocus 首次切换后旧许可仍在。Google → Outlook → 重启 → Google 使用共享样例，核对读取顺序、当前专注、旧许可清除、按 ID 恢复及联动启停。41/41。

## 4.14 切换前验证

- SwitchPreflightPreservesCurrentOnFailure 首次丢失原连接 ID，SwitchGoogleRefreshRetainsAndRotates 首次访问令牌为空。使用 `--filter Switch` 验证静默刷新、轮换、拒绝后取消、临时断网、文件占用和成功提交。重新验证前恢复测试端的正常授权状态。43/43。
- CalendarApplyCancelAndDisconnect 首次找不到目录按钮。显式开启交互测试，`dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter CalendarApplyCancel`。隔离窗口和 HTTP 验证加载、选择、保存、候选名称、取消和断开。完整回归中已有 KeyboardReleaseAtBothScales 曾在打开窗口及确认按钮状态处分别失败，串行试跑仍可复现。保留原测试与并行设置，随后的两轮完整回归均 22/22，间歇原因未确定。
- SwitchPartialResourceLossKeepsAccessibleCalendar 与 SwitchLateRenewalCannotReviveDisconnectedAccount 首次可用日历也被清空、并发续期发起两次。按资源报告失效、提示名称变化、按连接合并续期并丢弃已断开回调后 45/45。
- `--filter Contract` 下 ContractRateLimitSurvivesSwitchAndPreflight 首次开关联动及准备目录共请求三次。ContractVisibleTextAndBrokenContinuation 首次 HTML 换行粘连标签，修复后再现非字符串游标未被拒绝。按连接保留等待时间、保留文本分隔并拒收损坏的游标。离线 47/47，隔离 WPF 22/22。

## 4.15 第二阶段契约核对

2026-12-19 核对[来源规格](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)、[事件规格](../add-cloud-calendar-sources/specs/cloud-calendar-events/spec.md)、[读取契约](../add-cloud-calendar-sources/provider-contracts.md)及 [Windows 注册与验证说明](../../../docs/windows-development.md#6-接入云端日程)。复用 fixtures/calendars 下的三个输入和 expected.json，未修改共享数据。

| 核对项 | Windows 实现和验证边界 |
| --- | --- |
| C01–C03 | 首次未配置且关闭。Windows 无 Apple 依赖。Notion 内部只读连接、共享数据库、多源单选、属性 ID 和权限提示。实际共享与撤销待验。 |
| C04–C07 | 同名资源按 ID，当前候选名去重，重读目录提示检查改名，关闭保留选择。DPAPI 凭据独立保存，不记录响应。401 可续期时只重放一次，失效解除。 |
| C08–C12 | 以 Google 和 Outlook 替代 Apple 切换路径。确认前只验证目标，保存失败或取消不更换当前来源。重启切回免交互、单独断开及迟到请求隔离有离线用例。 |
| E01–E02 | Google 两项日历只读范围、展开重复实例及原始起点。Graph Calendars.Read、offline_access、UTC、ImmutableId、例外与完整正文。真实系统浏览器授权和组织租户策略待验。 |
| E03–E04 | Notion 2026-12-01 只读查询，指定列、改名、删除、分段备注、跨日与截断。待核对真实工作区数据源可见性及撤权错误。 |
| E05–E06 | 合成时间轴、明确偏移或无歧义时区、七天相交窗口、完整分页，异常不发布半页。 |
| E07–E09 | 已有相邻时间线加本组时钟测试，五分钟轮询、完整空集、错误状态、限流等待、临时故障不新开和十分钟截止。Chrome 实际下发留后续组。 |

第二阶段 8.2–8.5 与 Windows 8.2 全部保留，未连接真实账号，未执行跨平台联合验收。

## 最终回归

在 apps/windows 运行 `dotnet restore`、`dotnet build --no-restore`，7 个项目 0 警告、0 错误。`dotnet test --no-build` 通过规则 31/31、离线 47/47，默认跳过交互 22 项。单独设置 `YTIV_INTERACTIVE_TESTS=1` 后运行 `dotnet test tests/Ytiv.Interactive.Tests --no-build`，22/22 通过。仓库根目录 `git diff --check` 和新增文件尾空白检查通过，`openspec.cmd validate --all --strict` 3/3。Windows 进度 38/66，下一项 5.1。
