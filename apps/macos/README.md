# macOS 客户端

这里包含 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

应用级的 `AppRuntime` 持有模式库、调度器和菜单栏入口，窗口关闭不会停止调度。启用日历联动后，`CalendarFeed` 在独立 actor 中读取未来七天内及当前仍在进行的事件，转换为 [FocusCore](../../packages/FocusCore/README.md) 的输入。重复日程用条目标识和原定发生时间区分实例。

`FocusMonitor` 以实际时间计算剩余秒数，按下一次状态变化、日历通知和唤醒事件重算，并定期刷新查询窗口。权限丢失时清空当前会话和规则快照，旧请求的结果不会覆盖新状态。日历只读检查与自动联动分开控制。

客户端通过本地消息端口响应 [Chrome 扩展](../../extensions/chrome/README.md)的连接检查和同步。`ChromeSession` 在主线程读取专注快照，验证网站放行请求并打开已有的长按界面。`FocusMonitor` 负责同步超时与临时许可，`ApplicationGuard` 按当前判定切离 Chrome。协议及运行步骤见[扩展说明](../../extensions/chrome/README.md)。登录启动使用系统的 `SMAppService.mainApp`，测试用隔离的注册状态替代真实登录项。

临时放行和提前结束共用调度器中的单次专注状态。日历起止使用系统时间，长按、等待与放行到期使用单调时钟。提前结束只从本地调度输入中排除当前实例，其他重叠日程立即重新参与匹配。许可和跳过记录仅保留在内存中。

`ApplicationGuard` 监听前台激活通知和日程、临时许可变化，按实时前台进程检查 `FocusMonitor` 的应用判定。受限时尝试隐藏并切回当前状态页。只有本次日程中的单应用许可才会触发返回原进程，普通关闭提示和日程结束不会自动重新打开应用。

界面测试使用独立的 `YtivTestPad` 目标验证隐藏、未保存内容保留和许可到期。此目标仅供 `YtivUI` 测试使用。测试中包含真实长按及等待，运行时请勿切换前台窗口。

[返回仓库首页](../../README.md)
