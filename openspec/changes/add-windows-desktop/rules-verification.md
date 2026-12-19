# 第 2 组规则验证记录

在 Windows 11 x64、.NET SDK 10.0.405 上，从 `apps/windows` 执行 `dotnet test tests/Ytiv.Core.Tests --no-restore --filter <测试名片段> --logger "console;verbosity=normal"`。下文列出公开入口测试名、首次断言失败及移除筛选后的规则库回归数量。使用固定 UTC 和显式传入的单调时间，不读取真实日历。

## 2.1 模式校验与候选过滤

- `OnlyConfiguredEnabledProfilesCanWin` 首次预期 study，实际为空。按日历名匹配启用模式，停用及无条件者均不参加，3 项通过。
- `InvalidProfileIsExcluded` 首次选中含空格标签的 invalid。加入名称、标识、标签和列表校验后跳过无效模式，4 项通过。

## 2.2 完整标签

- `FullTitleTagBeatsCalendar` 首次返回 study，预期 jp。按 Swift 的标点和空白分词、忽略大小写，优先匹配标题标签，5 项通过。
- `NotesMatchWholeTagsOnly` 首次备注 #JP 仍返回 study。加入备注后返回 jp，#japanese、复合标签及嵌入词中的 #jp 均不命中，6 项通过。

## 2.3 唯一决策与边界

- `OnlyOngoingTimedEventsParticipate` 首次选中取消项，过滤全天、取消和区间外事件后 7 项通过。
- `OverlapWinnerIsIndependentOfInputOrder` 首次选择 calendar。按标签、较晚开始、模式顺序和实例键排序，正反输入均选 b，8 项通过。
- `NextChangeSkipsHiddenBoundariesAndIncludesAdjacentInstances` 首次空档返回 null。排除无效区间，只考虑优先于当前项的未来开始和当前截止，覆盖期间不误切换，相邻实例无空档，9 项通过。

## 2.4 名单快照

- `ExtendedInterviewKeepsOriginalListThenResumesStudy` 首次读到新名单 player。保留已选模式、刷新事件时间后，名单仍为 pad，10:15 恢复学习，10 项通过。
- `CoveredSnapshotSurvivesUntilOccurrenceIsRemoved` 首次移除再加入仍为 pad。只保留输入中仍进行的已选实例，短暂覆盖后恢复原名单，移除再加入改用 player，11 项通过。
- `RetaggingSelectsANewModeButUnrelatedTagsPreserveTheList` 首次改标签后仍为 study。事件标签集或日历变化时重新匹配，仍命中同一模式时沿用快照，12 项通过。

## 2.5 应用与站点名单

- `ApplicationPolicyControlsListedAndUnlistedApps` 首次允许黑名单中的 Chrome，按三种策略判断应用后 13 项通过。
- `SharedDomainPolicies` 首次未拦截 youtube.com，仅精确匹配后子域名仍被放行。按点分边界、大小写和末尾根点判断后，复用的 9 个案例全部通过。`AllowedSiteCannotOverrideBlockedBrowser` 回归确认应用优先，合计 15 项通过。
- `InvalidRuleListsAreRejected` 首次把含协议的 URL 判为有效域名。核对规范域名、名单唯一性与策略范围后，16 项通过。

## 2.6 临时许可

- `HoldRequiresANonblankReason` 首次拒绝有效请求，校验非空且不保留理由后 17 项通过。
- `ThirtySecondsGrantsOnlyTheExactTarget` 首次满 30 秒仍无许可。增加单调截止和类型、目标精确匹配，18 项通过。
- `CancellingAtTwentyNineSecondsResetsTheHold` 首次松开后仍可完成。清除等待请求，重新连续计时，19 项通过。
- `DefaultGrantExpiresThreeMinutesAfterActualCompletion` 首次第 215 秒仍有效，改为第 35 秒实际完成后计 180 秒，20 项通过。
- `CustomDurationAppliesToNewGrants` 首次自定义 1 分钟到期仍有效，接入统一分钟设置，21 项通过。

## 2.7 会话隔离

- `AdjacentOccurrenceClearsGrantAndPendingHold` 首次相邻实例仍获放行。实例变化清除许可和申请，同实例重读不清除，22 项通过。
- `ProfileChangeOnSameEventClearsExceptions` 首次同一事件改标签切换模式后仍获放行，补上模式标识比较后 23 项通过。
- `IdleCalendarCannotStartAHold` 首次空闲时仍接受长按，绑定当前会话后 24 项通过。

## 2.8 提前结束

- `EndRequiresCurrentSessionAndReason` 首次未接受有效请求，加入会话及非空理由校验，25 项通过。
- `EndWaitsSixtySecondsAndRequiresManualConfirmation` 首次等待满 60 秒再确认仍未结束。按单调截止判断并重新评估当前日程，59 秒无效，到时不自动结束，确认才结束，26 项通过。
- `EndSkipsOnlyThisOccurrenceAcrossRefreshes` 首次重读 series-1 复活。按实例键在调度器内保存跳过记录，重叠项接替，下一实例生效，27 项通过。`CancelOrSwitchDuringWaitCannotEndTheNextSession` 回归验证取消和确认前切换均不会跳过，28 项通过。

## 2.9 两端逐步回放

- `ActiveGrantsReportOnlyUnexpiredTargets` 首次有两项许可却返回空集。实现按单调截止枚举全部有效目标后，29 项通过。
- 按[共享样例说明](../../../fixtures/README.md#专注时间线)运行 .NET `SharedTimelineDecisions` 和 Swift `testSharedTimelineDecisions`。两端对原 5 条时间线的 20 步全部通过，按独立预期逐项验证实例、模式、下次切换、名单和有效许可。每条时间线独立初始化，时间容差 0 秒。
- 新增最小案例 `unicode-tag`，预组合标签匹配分解形式。Swift 命中 book，.NET 首次返回 null。对输入和配置标签做 NFC 规范化，原预期不变，回归 30 项通过。`CanonicallyEquivalentTagsCountAsDuplicates` 首次接受等价重复标签，校验同步规范化后 31 项通过。
- [复跑命令](../../../fixtures/README.md#专注时间线)实测 .NET 发现并通过 3 项，Swift 分别通过 2 项和 1 项。两端均读到 6 条时间线、21 步、9 个域名案例和 11 条协议消息，所有检查点一致。
- 全量 `swift test --package-path packages/FocusCore` 在 WSL Ubuntu 24.04、Swift 6.0.3 上 32/32 通过。本机临时工具链另传 `--scratch-path "$root/build" -Xswiftc -sdk -Xswiftc "$root/sysroot"` 指定本地开发头文件，未在 Mac 原生复验。
- Windows `dotnet restore`、`dotnet build --no-restore` 成功，7 个项目无警告、无错误。`dotnet test --no-build --logger "console;verbosity=detailed"` 规则 31、离线 7 项通过，专用编辑器交互 1 项按设计跳过。在 `extensions/chrome` 执行 `.\node_modules\.bin\tsc.cmd` 和 `node --test tests/sites.test.js tests/protocol.test.js`，2 项通过。未进行浏览器联调或真实授权。
