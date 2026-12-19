# FocusCore

这是独立的 Swift 包。Phase 1 只验证包可单独构建，以及源文件不导入 AppKit 和 EventKit。在本目录运行 `xcrun swift test`。

后续将通过公开接口输入固定日程和可控时间，验证标签优先级、重叠日程、长按中断和许可到期。域名判断将使用与 Chrome 扩展共用的[测试样例](../../fixtures/README.md)。

[返回仓库首页](../../README.md)
