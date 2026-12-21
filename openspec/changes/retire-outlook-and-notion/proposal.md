# Proposal

## Why

减少云端日历的配置和维护成本。macOS 保留 Apple 日历和 Google Calendar，Windows 保留 Google Calendar。

## What Changes

- **BREAKING** 移除 Outlook 和 Notion 直连、授权入口、网络访问、专用依赖和客户端配置要求。
- 升级时移除旧连接并清理其本机凭据。若旧来源正在生效，关闭联动，等待用户重新选择。保留专注模式、名单和仍受支持的日历连接。
- 双平台 OAuth 客户端配置计划仅保留 Google。

## Capabilities

### New Capabilities

- `calendar-source-retirement` 约定升级时的连接迁移和数据保护。

### Modified Capabilities

无已归档规格。同步调整未归档的日历连接、云端日程、Windows 桌面与设置规格。保留旧版测试和验收记录作为历史依据。

## Impact

涉及 Swift 客户端、WPF 桌面端、共享样例、使用与发布配置说明。继续使用平台凭据保护及既有失败重试机制。不会删除服务端数据或修改 Apple 系统日历账号。
