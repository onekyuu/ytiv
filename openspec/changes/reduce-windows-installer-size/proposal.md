# Proposal

## Why

Windows 桌面和 Chrome 本机宿主各自携带了 .NET 运行时，造成安装包与更新下载重复。第四阶段按用户选择只提供精简版。

## What Changes

- **BREAKING** 两个程序共用系统安装的 .NET 10 Desktop Runtime x64，安装包不再附带运行时。
- 安装或升级时如缺少依赖，说明下载来源和可能的管理员权限请求。用户同意后自动下载、验证并运行微软安装程序，复检通过后继续安装 Ytiv。保留手动安装和取消入口。
- 使用 LZMA2 整体压缩，保留原有单文件入口、扩展、宿主注册、安装路径和校验文件。

## Capabilities

### New Capabilities

- `windows-installer-size` 约束两个程序的发布方式、运行时检测、引导安装和精简版验证。

### Modified Capabilities

第三阶段尚未归档。本变更取代 windows-distribution D01 内置运行时的要求。D02–D04 保持不变。

## Impact

影响 Windows 发布、安装和卸载前提。已安装旧版的设备也需先检查运行时。安装 .NET 可能需要管理员权限，Ytiv 仍为当前用户安装。Mac 客户端及消息协议不变。[双平台构建与发布](../add-cross-platform-release-pipeline/proposal.md)仅分发这一种 Windows 安装器。
