# 共享测试样例

这里存放 [Swift 规则包](../packages/FocusCore/README.md)、[Mac 客户端](../apps/macos/README.md)和 [Chrome 扩展](../extensions/chrome/README.md)之间需要保持一致的测试数据。各模块的测试代码随模块维护。

- [标签样例](tag-rules.json)由 Swift 和 .NET 读取，验证 11 个标签的配置校验与完整匹配。分隔标点不可作为标签内容，保留连字符、下划线与 Unicode 字符。运行下方 SharedFixtureTests 即可覆盖。
- [域名样例](domain-rules.json)给出限制方式、域名名单、主机名和预期放行结果。Swift、.NET 和 Chrome 扩展共用这组样例。
- [页面样例](allowed-pages.json)由 Swift、.NET 和 Chrome 扩展共用，验证普通网页、BV 视频、YouTube 和无效输入。通信样例中的 `pageState` 按顺序对应标准化后的 `https://www.bilibili.com/video/BV1AbC2De3Fg`、`https://www.youtube.com/watch?v=aBcdEFg_1-2` 和 `https://example.org/Docs?id=12`。
- [手动专注样例](manual-focus.json)以当前时间为第 0 分钟，第 120 到 180 分钟有日历专注。各行给出开始偏移、时长（均为分钟）和独立预期的冲突结果，供两端 ManualFocusTests 使用。
- [通信样例](chrome-protocol.json)提供 Chrome 同步、Edge 同步（`edgeSync`）、规则、解除和放行请求以及无效数据。Mac 与 Chrome 测试由此核对同一份[通信协议](../extensions/chrome/README.md#本机协议)。
- [云端日历样例](calendars/)提供 Google Calendar 的合成响应。以 [expected.json](calendars/expected.json) 为共同的独立预期，样例时段为 UTC 00:00–01:00。实例 ID 使用简写，仅供测试。
- [CalDAV 样例](calendars/caldav.json)由两端使用，覆盖发现、集合筛选、部分失权、七天 REPORT 和未展开的重复系列。以 2026-12-20 00:00 UTC 为起点，三个有效实例的开始偏移分别是 1800、86400、−1800 秒。

预期结果依据需求规格独立写出。使用虚构数据，避免提交个人日程、浏览记录或解锁理由。

## 结束提醒

[focus-reminders.json](focus-reminders.json) 由 Mac 的 FocusReminderTests 和 Windows 的 ReminderTests 共用。每条用例从第 0 秒开始执行学习模式，第 60 秒自然结束。`at` 为重算秒数，`next` 表示此时开始的另一实例的模式。`expected` 为空表示不提醒，否则依次列出结束模式和可选的接续模式。重复重算不再发送。

## 专注时间线

[focus-timelines.json](focus-timelines.json) 提供 7 条独立时间线、25 个检查点，覆盖日历或完整标签独立触发、交叠、同级排序、相邻实例、编辑延时与名单快照、长按中断和许可到期、Unicode 等价标签。预期按 W08–W10 手写。每条时间线独立初始化，步骤按数组顺序执行。

- 所有时间均为相对 2026-12-20 09:00:00 UTC 的整数秒，单调计时也从 0 开始。严格比较，不设容差。区间开始含、结束不含。
- `profiles` 按优先顺序排列，默认启用。缺省文本为空，缺省数组为空。应用和域名的 `blockedApps`、`blockedDomains` 表示黑名单。事件默认非全天、未取消，`id` 表示实例。
- 在 `at` 先按 ID 合并 `editProfile`、`editEvent` 字段并保持后续状态，再判断当前实例与模式。会话变化清除许可和申请。最后执行可选的 `hold`、`cancel` 或 `complete`。长按使用测试进程内的非空占位理由，时长采用 30 秒和默认放行 3 分钟。
- `expected` 给出当前实例、模式、下次实例切换时刻 `next`（无已知切换时为 null）、有效许可目标全集 `grants`，以及需要检查时的当前快照 `blockedApps`。许可到期不改变 `next`。前缀 `app:` 和 `site:` 分别标识应用和准确主机名。

两端分别通过公开接口逐步执行同一份输入，直接断言手写预期。`unicode-tag` 用预组合的 `é` 和分解的 `e\u0301` 检查等价标签。模式标识只用于测试映射，Swift 以名称保存合成标识，运行时仍用自身的 UUID 区分模式。

从根目录复跑共享检查和时间线。Mac 上可将 `swift` 换成 `xcrun swift`。

```sh
dotnet test apps/windows/tests/Ytiv.Core.Tests --filter "SharedFixtureTests|SharedTimelineDecisions|SharedDomainPolicies" --logger "console;verbosity=detailed"
swift test --package-path packages/FocusCore --filter SharedFixtureTests
swift test --package-path packages/FocusCore --filter testSharedDomainRules
```

预期读到 7 条时间线、25 步、9 个域名案例和 12 条协议消息（5 条有效、7 条无效）。每步严格比较实例、模式、下次切换、有效许可全集和可选的应用名单，时间容差为 0 秒。域名用例另行验证规则，协议仅核对数据结构和计数。

[返回仓库首页](../README.md)
