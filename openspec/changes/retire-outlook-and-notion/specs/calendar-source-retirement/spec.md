# Spec Delta

## ADDED Requirements

### Requirement: 仅显示受支持的日历来源
macOS SHALL 提供 Apple 日历和 Google Calendar，Windows SHALL 仅提供 Google Calendar。客户端 MUST 移除已退役服务的授权、读取入口和构建依赖。

#### Scenario: R01 选择日历
- **WHEN** 用户打开日历设置
- **THEN** 仅展示平台支持的来源，仍可多选 Google 日历，取消不改变已保存选择

### Requirement: 安全迁移旧连接
客户端 MUST 仅清理已移除来源的本机连接和凭据，保留其他选择和专注配置。

#### Scenario: R02 原来源已移除
- **WHEN** 旧配置选中 Outlook 或 Notion
- **THEN** 清空选择、暂停联动，不自动切换，不访问已移除服务，重启后仍保持暂停

#### Scenario: R03 原来源仍可用
- **WHEN** 用户保留了旧连接但选中 Google 或 Apple 日历
- **THEN** 保留当前选择及开关，将旧连接凭据加入清理队列，清理失败可重试

#### Scenario: R04 配置含未知来源
- **WHEN** 配置中的来源值无法识别
- **THEN** 不覆盖原文件，不把未知来源当作可用的日历连接
