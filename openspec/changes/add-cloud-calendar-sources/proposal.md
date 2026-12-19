# Proposal

## Why

第二阶段让在 Google Calendar、Outlook 和 Notion Calendar 安排任务的用户直接沿用 Ytiv 的专注模式。用户无需安装这些客户端，也无需把日程复制到 Apple 日历。

## What Changes

- 在「设置与连接」单选 Apple 日历、Google Calendar、Outlook 或 Notion。每台设备可保留各来源的授权和日历选择，开启自动专注时只有选中的来源生效。
- 以 Google 替换 Apple 为例，完成授权和日历选择并确认后，停止 Apple 读取，清除旧日程及限制，只从所选 Google 账号读取。切回已授权来源时复用有效凭据和上次选择，无需重复授权。取消或授权失败保留原选择。切换成功后不会因新来源无日程、离线或撤权自动切回 Apple。
- 同一 Google 或 Outlook 账号可勾选多个日历，Apple 沿用 EventKit 的已有范围。Notion 只读取选定数据源中有明确起止时间的页面。沿用标题、备注标签和日历名匹配规则。[官方依据与数据格式](provider-contracts.md)
- 默认使用离线样例验收。另设无需第三方桌面客户端的真实账号只读检查。

## Capabilities

### New Capabilities

- `calendar-connections` 分别管理各来源的授权和日历选择，单选生效来源，支持单独断开。
- `cloud-calendar-events` 从当前云端来源读取定时实例，处理刷新、过期与故障。

### Modified Capabilities

无。第一阶段 [calendar-focus](../add-macos-calendar-focus/specs/calendar-focus/spec.md) 已完成任务，尚未归档到主规格。选用 Apple 时保留第一阶段行为。

## Impact

涉及 macOS 客户端、Keychain、浏览器授权回调、三家 HTTPS API、测试夹具和使用说明。FocusCore 继续负责匹配，Chrome 继续接收既有规则。无需 Ytiv 云服务，保留原配置和 Apple 授权状态。

范围不含写回日程、完整复制 Notion Calendar 视图、跨来源合并或自动切换、后台推送服务器或多设备同步。
