# macOS 客户端

这里包含 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

Phase 1 通过 EventKit 只读检查指定日历。客户端还通过本地消息端口响应 [Chrome 扩展](../../extensions/chrome/README.md)的连接检查，宿主只接受指定扩展来源的握手消息。后续的模式判断将由 [FocusCore](../../packages/FocusCore/README.md) 提供。

后续测试重点是日历授权变化、睡眠唤醒、前台窗口切换和解锁交互。使用独立的测试日历与 Chrome 配置，避免影响日常工作。

[返回仓库首页](../../README.md)
