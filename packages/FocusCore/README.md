# FocusCore

这是独立的 Swift 包。在本目录运行 `xcrun swift test`。模式和名单判定只依赖 Foundation，无需日历权限。

`FocusSettings.profiles` 的数组顺序即列表顺序。`SettingsFile` 校验配置后原子写入，损坏文件会阻止覆盖。`FocusProfile.permits(appID:host:)` 先检查应用，再检查可选的主机名。域名测试读取[共享样例](../../fixtures/domain-rules.json)。

## 日程判断

复用同一个 `FocusSchedule`，调用 `evaluate(events:profiles:at:)`，传入完整的进行中和即将开始的日程、按列表顺序排列的模式及当前时间。每个 `FocusEvent.id` 代表一次日程，重复日程的各次实例必须能区分，同一次的结束时间变更应保持 ID 不变。

- `current` 给出唯一选中的日程和模式。日程从开始时刻起生效，到结束时刻失效。全天、取消、时长非正的日程不参与。
- 标题和备注中的完整标签优先于日历名称，英文忽略大小写。同级取后开始者，再按模式列表顺序。以上条件完全相同时按日程实例 ID 稳定选择，避免输入顺序变化导致跳动。
- `nextChange` 是所给日程中下次会改变选中实例的时刻。空档期返回下一条匹配日程的开始时间，无已知变化时为 `nil`。相邻的同模式日程也会切换实例。
- 生效时的模式配置保留在内存中。临时被覆盖再恢复时继续使用原名单，日程改期立即更新，修改标签或所属日历可切换模式。结束、取消或从输入中移除实例会释放对应快照。

运行 `xcrun swift test --filter FocusScheduleTests` 可用固定日程验证上述行为。规则包不会访问系统日历或启动后台计时器。

## 单次专注的例外

每个日程实例和模式组合使用独立的 `FocusExceptions`。调用方传入同一单调时钟的秒数，模式或日程切换时重置。理由只做非空校验，状态中只保留申请类型、目标和截止时刻。

- `beginHold` 开始长按，提前松开时调用 `cancel()`。连续满 30 秒后，`completeHold` 以实际完成时刻及全局分钟数创建许可。应用标识和规范化主机名分别精确匹配。
- `allows` 每次都核对截止时刻，`expire` 用于主动清理已过期的显示项。
- `requestEnd` 开始独立的 60 秒等待，只有用户确认时才调用 `confirmEnd`。到时不会自行结束。

在包目录运行 `xcrun swift test --filter FocusExceptionTests` 验证时间边界。

[返回仓库首页](../../README.md)
