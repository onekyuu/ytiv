# macOS 客户端

这里包含 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

应用级的 `AppRuntime` 持有模式库、调度器和菜单栏入口，窗口关闭不会停止调度。启用日历联动后，`CalendarFeed` 在独立 actor 中读取未来七天内及当前仍在进行的事件，转换为 [FocusCore](../../packages/FocusCore/README.md) 的输入。重复日程用条目标识和原定发生时间区分实例。

`FocusMonitor` 以实际时间计算剩余秒数，按下一次状态变化、日历通知和唤醒事件重算，并定期刷新查询窗口。权限丢失时清空当前会话和规则快照，旧请求的结果不会覆盖新状态。日历只读检查与自动联动分开控制。

客户端通过本地消息端口响应 [Chrome 扩展](../../extensions/chrome/README.md)的连接检查。设置页显示最近收到握手的时刻。登录启动使用系统的 `SMAppService.mainApp`，测试用隔离的注册状态替代真实登录项。

[返回仓库首页](../../README.md)
