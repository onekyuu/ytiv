# Proposal

## Why

用户已在 Apple 日历里安排学习和休息，重复启动计时器、关闭分心应用容易打断准备日语面试的节奏。Ytiv 应按日程自动切换 Mac 上的应用和网站限制，让用户只维护一份时间表。

## What Changes

- 用户创建可复制的专注模式，设置日程标签、所属日历、应用及网站名单。
- 自动选出当前唯一模式。日程调整、权限变化和睡眠唤醒后，重新判断限制。
- 从菜单栏查看状态，在 Mac 上拦截受限应用，在 Chrome 中将已打开和新访问的受限网站重定向到本地拦截页。
- 提供单目标限时放行和提前结束本次日程两种操作。处理扩展断开与客户端退出，避免无限期限制。

## Capabilities

### New Capabilities

- `focus-profiles` 管理独立模式、列表顺序、名单和本地设置。
- `calendar-focus` 按日历选择、切换和恢复单一专注模式。
- `mac-focus` 提供菜单栏、状态界面和前台应用软拦截。
- `focus-exceptions` 控制长按放行、到期收回和提前结束本次专注。
- `chrome-focus` 执行网站限制、保留返回入口并处理连接异常。
- `mac-distribution` 提供面向少量朋友的本地 DMG、Chrome 引导和更新清理。

### Modified Capabilities

无。第一版从空白工程开始。

## Impact

以 [产品需求文档](../../../docs/PRD.md) 的 A01–A18 为验收依据。涉及 macOS 客户端、独立 Swift 包、Chrome 扩展与本地通信宿主。需要日历读取授权和扩展访问权限。

范围限于个人 Mac。独立番茄钟循环、完整日历编辑器、使用统计、云端同步、Windows 和 iPhone 客户端均不在本次变更内。
