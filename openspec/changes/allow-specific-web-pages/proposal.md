# Proposal

## Why

用户希望专注期间能看指定课程，又不能打开同站其他视频。现有域名白名单会放行整站，原样比较完整链接又会把追踪参数当成不同内容。

## What Changes

- 仅在网站白名单中增加具体页面，支持粘贴 HTTP(S) 网址。普通网页忽略常见追踪参数，B 站、YouTube 按视频标识匹配。
- 保留原有域名和子域名匹配、互斥策略、应用限制及按主机名临时放行。黑名单不支持网址，不增加黑白名单并行或例外模式。

## Capabilities

### New Capabilities

- `website-allowlist-pages` 规定具体页面的配置、同步、匹配和回归边界。

### Modified Capabilities

无已归档规格。补充[模式名单](../add-macos-calendar-focus/specs/focus-profiles/spec.md)、[双端协议](../add-windows-desktop/specs/windows-chrome/spec.md)，沿用[聚焦检查](../refine-chrome-focused-tab-blocking/specs/focused-tab-blocking/spec.md)。

## Impact

涉及 Swift、.NET 模式和编辑器、两端规则快照、Chrome 扩展、合成样例和说明。扩展 ID、权限、日历及应用拦截不变。
