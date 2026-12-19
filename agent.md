# Ytiv 跨设备交接

在新电脑上克隆本仓库的 `main`，用 Codex 打开包含 [AGENTS.md](AGENTS.md) 的仓库根目录。要开始 Windows 开发，请先按 [Windows 开发说明](docs/windows-development.md)完成环境检查。

## 交接时的进度

以 [v0.2.0](https://github.com/onekyuu/ytiv/releases/tag/v0.2.0) 发布后的状态为基线。此表是交接快照，继续开发时以 `openspec list --json` 和各阶段任务清单为准。交接文档在发布后加入 Git，检出旧发布标签会缺少本文和规划文件。

| 阶段 | 交接时进度 | 接手时注意 |
| --- | --- | --- |
| [一 · macOS 与 Chrome](openspec/changes/add-macos-calendar-focus/tasks.md) | 45/45 | 已完成，未归档。旧记录中的文档忽略规则已取消 |
| [二 · 云端日历](openspec/changes/add-cloud-calendar-sources/tasks.md) | 52/56 | 自动验收已完成。[验收报告](openspec/changes/add-cloud-calendar-sources/acceptance.md)列明仍需真实环境的 8.2–8.5。不要据离线结果勾选 |
| [三 · Windows](openspec/changes/add-windows-desktop/tasks.md) | 0/66 | 规划齐全。下一项为 1.1 创建工程，尚无 Windows 应用或安装包 |

Windows 可以先做离线工程与规则测试。已有[三个日历来源的合成响应](fixtures/calendars/)和[接口说明](openspec/changes/add-cloud-calendar-sources/provider-contracts.md)，无需安装日历客户端或迁移 Mac 钥匙串。v0.2.0 DMG 未配置 Google 和 Microsoft 客户端 ID。

## 在新会话继续

可直接发送以下任务，并按实际进度调整范围。

> 阅读 AGENTS.md 和 docs/windows-development.md，核对 add-windows-desktop 的 OpenSpec 状态和工作区。按该变更执行第 1 组，从第一项未完成任务开始。复用仓库夹具，按 TDD 记录验证结果，区分本机已验证与需要回到 Mac 复验的项目。保留第二阶段的真实账号待验收项。

[返回仓库首页](README.md)
