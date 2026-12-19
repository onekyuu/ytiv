# Proposal

## Why

第三阶段让用户在 Windows 电脑上按同一份云端日程独立执行本机专注规则。用户可以只用 Windows 完成配置和日常使用，Mac 无需运行或在线。

## What Changes

- 提供 Windows 11 x64 桌面客户端，支持通知区域常驻、可选登录启动、模式管理、状态查看、临时放行及提前结束。
- 按[第二阶段方案](../add-cloud-calendar-sources/proposal.md)在 Google Calendar、Outlook 和 Notion 数据库定时条目中单选一个来源。每台设备独立选择，切换时保留各来源的授权和日历选择，切回时复用有效授权。同一时间只有选中的来源参与调度。
- 支持选择本机应用、按前台窗口进行软拦截、保留未保存工作，遇到无法控制的窗口时说明覆盖范围。
- 复用同一个 Chrome 扩展及版本 1 消息协议，增加 Windows 宿主、当前用户安装、修复、升级和移除流程，保留现有 Mac 连接。

## Capabilities

### New Capabilities

- `windows-desktop` 管理 Windows 上的常驻、模式、云端日程、专注切换和解除。
- `windows-app-focus` 识别 Windows 应用并安全处理前台限制和恢复。
- `windows-chrome` 在 Windows 上连接 Chrome、同步限制和办理放行。
- `windows-distribution` 支持普通用户安装、更新、修复和卸载。

### Modified Capabilities

无。当前主规格为空，第一阶段已完成但尚未归档。第二阶段的 macOS 实现和自动验收已完成，[真实账号验收](../add-cloud-calendar-sources/acceptance.md)尚未完成。本变更新增 Windows 场景，沿用前两阶段的行为契约。

## Impact

预计新增 `apps/windows/`，补充 `fixtures/` 的跨平台案例并调整 `extensions/chrome/` 的宿主选择与提示。需要 Windows 构建及交互式验收环境。技术选择与官方依据见[设计](design.md)。

本阶段按[产品需求第 5 节](../../../docs/PRD.md)保留各设备独立执行的边界。不迁移 Mac 应用标识、令牌或实时专注状态，不提供 Windows 端 EventKit、本地 Outlook COM、独立 iCloud 接入、Edge 网站扩展、系统服务或防绕过强制锁机。Windows 10、ARM64 原生包和商店发布留待单独评估。
