# Proposal

## Why

当前扩展只为 Chrome 提供完整的安装、同步和断线保护。Edge 用户需要在 macOS 和 Windows 上使用同一套网站限制，并能单独确认 Edge 是否正在同步。

## What Changes

- 两端增加 Microsoft Edge 稳定版的本机通信注册、安装引导、修复、升级和移除。保留现有 Chrome 集成和扩展 ID。
- 同一份扩展复用现有网站规则，分别展示 Chrome 和 Edge 的连接、最近同步及无痕或 InPrivate 授权状态。
- 独立判断每个浏览器是否需要断线保护，避免一个浏览器的正常心跳掩盖另一个浏览器的掉线。

## Capabilities

### New Capabilities

- `edge-support` 定义双浏览器接入、独立监测、网站限制及断线恢复。

### Modified Capabilities

主规格尚未归档。补充 [Mac 分发](../add-macos-calendar-focus/specs/mac-distribution/spec.md)和 [Windows 浏览器接入](../add-windows-desktop/specs/windows-chrome/spec.md)，沿用[聚焦标签页](../refine-chrome-focused-tab-blocking/specs/focused-tab-blocking/spec.md)及[单页白名单](../allow-specific-web-pages/specs/website-allowlist-pages/spec.md)规则。

## Impact

涉及 `extensions/chrome`、两端桌面客户端、Native Messaging 宿主及注册、安装包、共享协议样例和说明。可独立于[手动专注](../add-manual-focus/proposal.md)实施。
