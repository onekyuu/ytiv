# Ytiv 仓库协作约定

Ytiv 根据用户日程在本机切换专注模式，限制前台应用与 Chrome 网站。每台设备独立执行，Mac 和 Windows 可以共用日程，各自维护模式、名单和放行状态。

## 开始工作

1. 在仓库根目录查看 `git status --short --branch`、`openspec list --json`。保留已有编辑，按用户指定的阶段和任务组工作。
2. 阅读 [OpenSpec 配置](openspec/config.yaml)及目标变更的 `proposal.md`、`design.md`、`specs/*/spec.md`、`tasks.md`。用 `openspec instructions apply --change <变更名> --json` 核对输入和未完成项。未归档的规格在 `openspec/changes/` 下。
3. [PRD](docs/PRD.md)记录第一版需求，后续行为由对应变更补充。跨设备接手时先看[阶段交接](agent.md)和 [Windows 开发说明](docs/windows-development.md)。不要把规划中的目录或待验收项当作已有实现。

## 代码归属

| 位置 | 责任 |
| --- | --- |
| [packages/FocusCore](packages/FocusCore/README.md) | Swift 规则库。模式、名单、日程决策和解除逻辑不依赖系统 UI、网络或日历权限 |
| [apps/macos](apps/macos/README.md) | SwiftUI、EventKit、云端连接、调度、应用软拦截和 Native Messaging 宿主。调整工程先改 `project.yml`，在该目录运行 `xcodegen generate` 并核对工程差异 |
| [extensions/chrome](extensions/chrome/README.md) | TypeScript、Manifest V3、网站执行和协议。维护同一扩展 ID，修改宿主选择时同时验证连接探测和持续同步 |
| [fixtures](fixtures/README.md) | 跨平台合成输入与独立预期。相同行为共用样例，避免复制两套随实现变化的预期 |
| `apps/windows/` | 第三阶段计划中的 .NET 规则库、WPF 桌面、宿主与测试。按 [Windows 设计](openspec/changes/add-windows-desktop/design.md)确定实际落点 |

## 保持的行为

- 每台设备同时只调度一个来源。切换保留各自授权和资源选择，取消切换保留原状态，失效不自动切换。只读访问日历。Notion 仅覆盖已共享数据源中有明确起止时间的页面。
- 只选一个模式。完整标签优先于日历名，再按较晚开始时间和模式顺序判断。日程开始含、结束不含，全天和取消项不触发。区分重复实例，当前名单快照与日程调整分别处理。
- 前台限制必须保留进程、未保存内容和必要系统操作。临时放行限定当前实例和目标，提前结束只跳过本次。Chrome 断线仍需有明确截止时间。
- 本机凭据使用平台保护机制。禁止将真实令牌、账号授权文件、日程正文、解锁理由、浏览记录或未脱敏诊断写入 Git、共享样例和验收记录。Chrome 协议仅传递执行规则所需的信息。

## 实施与交付

- 项目文档与 OpenSpec 使用简体中文，保留 OpenSpec 结构标题和 `SHALL`、`MUST`。仓库内的 PRD、规格、任务和脱敏验收记录随代码维护。
- 新行为或缺陷修复逐项采用 TDD。先通过公开入口验证因目标行为缺失而失败，再做最小实现，复跑原用例和相关回归。测试名、命令、首次失败原因和通过结果写进对应任务记录。工具搭建、文档和联合验收按各自检查项验证。
- 默认使用合成数据、可控时钟和隔离配置。前台窗口测试只操作专用测试应用，浏览器联调用隔离配置。缺账号、权限、设备或测试未发现时，记录未验证范围，保留相关任务未勾选。
- 验证入口见[仓库测试说明](README.md#构建与测试)和 [Windows 开发说明](docs/windows-development.md)。改动共享规则、协议或样例时核对所有受影响的消费端。提交前检查新增文件、`git diff --check` 和 `openspec validate --all --strict`。
