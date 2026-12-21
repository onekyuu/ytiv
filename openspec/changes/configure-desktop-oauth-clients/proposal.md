# Proposal

## Why

v0.6.0 仅预置客户端 ID。Google 对当前两个桌面客户端的授权码交换和刷新请求均要求配套的客户端密钥。用户安装正式版后应能直接选择 Google Calendar，用自己的账号授权，无需导入开发者 JSON。

## What Changes

- 维护者分别为 macOS 和 Windows 注册 Google 桌面客户端。
- 按平台从仓库变量读取 ID、从 Actions Secrets 读取桌面客户端密钥，成对注入并检查产物。配置不全时禁用新连接。
- 逐平台验证 Google 日历的授权、刷新和撤权。

## Capabilities

### New Capabilities

- `desktop-oauth-clients` 约定日历客户端 ID 的来源、选择、发行检查和凭据边界。

### Modified Capabilities

无。沿用尚未归档的[日历连接](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)和 [Windows 桌面](../add-windows-desktop/specs/windows-desktop/spec.md)规格。

## Impact

涉及两端桌面应用、原生打包脚本、GitHub Actions、发布与日历配置说明。保留现有浏览器授权、只读权限和本机凭据保护。无需改动 Chrome、专注规则或安装器运行时引导。
