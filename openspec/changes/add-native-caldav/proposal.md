# Proposal

## Why

WPS 用户可以生成 CalDAV 专用凭据。通过 Apple 日历同步时，用户无法在 Ytiv 内判断服务端最近一次刷新结果。Windows 还缺少 Google 以外的日历来源。

## What Changes

- macOS 和 Windows 增加原生 CalDAV，只读直连用户指定的 HTTPS 服务，支持 WPS 及兼容服务。
- 提供连接测试、日历多选、确认、切换、重连和断开。每分钟查询所选日历，缓存已发现的集合地址。沿用现有七天查询、专注规则、状态和失效处理。
- 仅面向专注调度，不抓取历史档案，不写日历，不部署中转服务。

## Capabilities

### New Capabilities

- `native-caldav` 定义两端 CalDAV 连接、日历发现和实例读取。

### Modified Capabilities

无已归档规格。补充[云端连接](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)、[云端事件](../add-cloud-calendar-sources/specs/cloud-calendar-events/spec.md)和[来源迁移](../retire-outlook-and-notion/specs/calendar-source-retirement/spec.md)，保留已退役来源的迁移逻辑。

## Impact

涉及桌面客户端、系统凭据存储、共享合成样例、使用说明及三语隐私披露。无新增 Google 权限、Chrome 协议或专注规则。
