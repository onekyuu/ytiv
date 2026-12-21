# Spec Delta

## ADDED Requirements

### Requirement: 双平台预置日历客户端 ID
macOS 和 Windows 正式版 SHALL 预置本平台的 Google 桌面客户端 ID 和配套密钥。用户 MUST 主动选择服务并授权后才能建立新连接。

#### Scenario: O01 干净安装
- **WHEN** 未设置环境变量的用户启动正式版，在「设置与连接」打开 Google 日历入口
- **THEN** Google Calendar 可用，主动连接时才以对应 ID 打开系统浏览器，取消后原日历来源和调度保持不变

#### Scenario: O02 本地覆盖
- **WHEN** Windows 设置了本地 Google 客户端 ID
- **THEN** Google 连接和刷新使用本地 ID 和配套密钥。本地 ID 非空但缺少密钥时不得借用内置密钥。无本地 ID 时使用完整内置配置，忽略孤立密钥

#### Scenario: O03 开发构建缺少配置
- **WHEN** 缺少 ID 或配套密钥
- **THEN** 仅禁用 Google 新连接并说明原因，Mac 的 Apple 日历和已保存模式仍可用

### Requirement: 正式包校验与授权隔离
发行流程 SHALL 核对每个平台的 ID 和桌面客户端密钥，MUST 排除服务端密钥、账号授权文件及个人令牌。桌面密钥不得写入工作流日志、Chrome 扩展、宿主或额外附件。

#### Scenario: O04 正式构建配置异常
- **WHEN** 正式打包缺少必要变量、格式无效、平台映射错误或产物与预期不符
- **THEN** 指明受影响的平台和变量名，阻止交付和发布草稿，不回显配置内容

#### Scenario: O05 只读授权
- **WHEN** 用户授权、续期或撤销 Google 日历访问
- **THEN** 仅请求既有只读日历权限和必要身份及离线授权，令牌受本机保护，撤权后提示重连，不自动切换账号或来源

#### Scenario: O06 客户端认证
- **WHEN** 浏览器完成授权回调，或本机需要刷新访问令牌
- **THEN** 两次令牌请求都使用同一对客户端 ID 与密钥，浏览器网址不携带密钥。Google 拒绝客户端配置时显示脱敏提示，不将其误报为日历 HTTP 400 或暂时断网
