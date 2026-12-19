# Spec Delta

## Purpose

朋友可以在 macOS 14 及以上系统安装 Ytiv，无需 Xcode、Node.js 或付费账号。

## ADDED Requirements

### Requirement: 本地安装包
系统 SHALL 生成带版本号的只读 DMG，包含 Applications 快捷方式及带图标的 Ytiv.app。主程序和内置宿主采用 Universal Binary 与本地临时签名。说明未公证及系统可能提示的风险。

#### Scenario: 安装
- **WHEN** 用户挂载 DMG 并将应用复制到应用程序目录
- **THEN** 应用可独立运行，包含本机宿主及可加载的完整扩展，无个人配置或测试程序

### Requirement: Chrome 配置管理
系统 SHALL 在用户完成安装后自动注册当前用户的本机宿主，在固定目录提供已解压的扩展，支持修复、版本更新和移除。只管理本应用可识别的文件。

#### Scenario: 复制升级及卸载
- **WHEN** 正常覆盖升级或移除浏览器集成
- **THEN** 宿主指向安装位置，扩展升级后提示重新加载，移除后不会自动恢复，个人设置和无关文件不变

#### Scenario: 注册冲突
- **WHEN** 检测到不能确认归属的同名注册或导出目录
- **THEN** 不覆盖、不删除，展示可操作的冲突提示

### Requirement: 首次使用引导
系统 SHALL 提供可跳过、可再次打开的安装引导，说明日历权限、Chrome 手动加载、各配置文件和无痕授权范围。

#### Scenario: 首次打开
- **WHEN** 用户第一次打开应用
- **THEN** 用户可按需启用日历联动和打开扩展目录，能够识别安装状态与实际连接状态的区别
