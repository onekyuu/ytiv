# Proposal

## Why

用户想在日历空档临时专注一段时间。即使没有绑定日历、没有日历权限或当前离线，也应能直接选择已有模式，立即开始或指定开始时间。

## What Changes

- macOS 和 Windows 仅在空闲且没有手动预约时允许新建手动专注。日历专注生效期间，立即开始和预约未来时段都不可用。
- 在「当前状态」选择模式、本地开始日期和时间、自定义分钟数，确认前显示预计结束时间。
- 立即开始和预约都要检查整个手动时段。提交时若与已知的日历专注重叠，拒绝创建并提示调整时间。未匹配专注模式的普通日程不占用空档。
- 每台设备同时保留一段临时安排。创建后才出现冲突时，日历优先，手动专注只在原定区间的空档生效，结束时间不顺延。
- 复用现有应用与网站限制、临时放行、提前结束和通知。无需创建日历事件或更改自动专注开关。

## Capabilities

### New Capabilities

- `manual-focus` 定义本机一次性专注的创建、调度、冲突处理和结束。

### Modified Capabilities

主规格尚未归档。补充[日历调度](../add-macos-calendar-focus/specs/calendar-focus/spec.md)中的无匹配情形，沿用[解除规则](../add-macos-calendar-focus/specs/focus-exceptions/spec.md)和[结束提醒](../add-focus-end-notifications/specs/focus-end-notifications/spec.md)。

## Impact

涉及 Swift FocusCore、Windows Ytiv.Core、两端桌面调度与界面、浏览器快照截止时间、共享样例及使用文档。无需新增日历权限或外部服务。可独立于 [Edge 支持](../add-edge-support/proposal.md)实施。
