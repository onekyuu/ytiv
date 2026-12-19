# FocusCore

这是独立的 Swift 包。在本目录运行 `xcrun swift test`。模式和名单判定只依赖 Foundation，无需日历权限。

`FocusSettings.profiles` 的数组顺序即列表顺序。`SettingsFile` 校验配置后原子写入，损坏文件会阻止覆盖。`FocusProfile.permits(appID:host:)` 先检查应用，再检查可选的主机名。域名测试读取[共享样例](../../fixtures/domain-rules.json)。此阶段不执行日程匹配。

[返回仓库首页](../../README.md)
