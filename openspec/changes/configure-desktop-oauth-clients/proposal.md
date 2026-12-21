# Proposal

## Why

v0.5.0 后的下一阶段先补齐桌面端日历配置。macOS 构建未传入客户端 ID，Windows 依赖用户环境变量。用户安装正式版后应能直接选择 Google Calendar，再用自己的账号授权。

## What Changes

- 维护者分别为 macOS 和 Windows 注册 Google 桌面客户端。
- 将公开 ID 传入两端构建并核验最终产物。保留本地开发配置和缺少 ID 时按来源禁用的行为。
- 逐平台验证 Google 日历的授权、刷新和撤权。

## Capabilities

### New Capabilities

- `desktop-oauth-clients` 约定日历客户端 ID 的来源、选择、发行检查和凭据边界。

### Modified Capabilities

无。沿用尚未归档的[日历连接](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)和 [Windows 桌面](../add-windows-desktop/specs/windows-desktop/spec.md)规格。

## Impact

涉及两端桌面应用、原生打包脚本、GitHub Actions、发布与日历配置说明。保留现有浏览器授权、只读权限和本机凭据保护。无需改动 Chrome、专注规则或安装器运行时引导。
