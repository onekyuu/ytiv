# Proposal

## Why

菜单栏秒数变化会挤动相邻图标。手填日历名容易与实际来源不一致，用户也难以判断是否需要同时填写标签。双屏下切回 Ytiv 后，另一个屏幕上的受限窗口可能仍可见。

## What Changes

- 固定 Mac 专注倒计时所需的菜单栏宽度。
- 两端只从当前来源选择日历。说明日历和完整标签独立生效，用共享时间线覆盖这条规则。
- Mac 在限制生效时也检查已有可见窗口的后台应用，仍未隐藏的普通、全屏和最大化窗口逐个遮挡。

## Capabilities

### New Capabilities

- `desktop-focus-feedback` 约定触发条件、菜单栏布局和多屏拦截结果。

### Modified Capabilities

无已归档规格。同步更新未归档的[日历选择](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)与 [Windows 编辑器](../redesign-windows-desktop-ui/specs/windows-desktop-ui/spec.md)。

## Impact

涉及两端模式编辑、Mac 菜单栏和应用拦截、共享样例与使用说明。保留旧配置、标签优先级、日历只读权限和现有放行入口。
