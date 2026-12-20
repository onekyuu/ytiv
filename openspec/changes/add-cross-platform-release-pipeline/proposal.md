# Proposal

## Why

Ytiv 的两个桌面端已有本地构建脚本，发布仍需分别操作两台电脑。第四阶段让维护者从同一提交生成 macOS 和 Windows 安装包，并在公开发布前核对版本、校验值和未验收范围。

## What Changes

- GitHub Actions 在推送分支和提交 PR 时运行自动检查，手动触发时生成可下载的双平台内测包。
- 推送有效版本标签时重新检查该提交，复用原生打包流程。两端均通过后自动创建或续传 GitHub Release 草稿，附 DMG、Windows 精简安装器及各自的 SHA256 文件。
- 发布说明标注实际签名、公证、.NET 依赖和仍需人工核对的项目。由维护者确认后公开。

## Capabilities

### New Capabilities

- `cross-platform-release` 管理触发方式、原生构建、版本一致性、产物校验、权限及草稿重试。

### Modified Capabilities

无。沿用 [Mac 发行规格](../add-macos-calendar-focus/specs/mac-distribution/spec.md)以及 [Windows 精简版规格](../reduce-windows-installer-size/specs/windows-installer-size/spec.md)，包含同一扩展身份及 [第四阶段图标](../refine-chrome-focused-tab-blocking/specs/focused-tab-blocking/spec.md)。

## Impact

后续实现涉及 .github/workflows、两端本地构建与版本输入、扩展构建及发布说明。保留本地构建入口。范围不含自动公开发布、自动更新客户端、购买证书或把个人日历授权交给 CI。
