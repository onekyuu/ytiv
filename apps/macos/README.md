# macOS 客户端

这里将存放 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

客户端通过 EventKit 读取 Apple 日历，将日程和当前时间交给 [FocusCore](../../packages/FocusCore/README.md) 判断。菜单栏、前台应用拦截和发给 [Chrome 扩展](../../extensions/chrome/README.md) 的规则都使用同一份判断结果。

测试重点是日历授权变化、睡眠唤醒、前台窗口切换和解锁交互。使用独立的测试日历与 Chrome 配置，避免影响日常工作。

[返回仓库首页](../../README.md)
