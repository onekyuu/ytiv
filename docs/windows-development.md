# Windows 开发说明

第三阶段目标是在 Windows 11 x64 上独立运行 Ytiv。交接时已有 [OpenSpec 规划](../openspec/changes/add-windows-desktop/proposal.md)、[技术设计](../openspec/changes/add-windows-desktop/design.md)和[任务清单](../openspec/changes/add-windows-desktop/tasks.md)，尚未创建 `apps/windows/`。下文将现在就能做的检查与建好工程后才能执行的命令分开。

## 1. 准备 Windows 环境

使用 Windows 11 x64 和 PowerShell。建议将项目放在本机磁盘。开发和测试用标准用户运行，安装工具时按系统提示操作。

| 工具 | 用途 |
| --- | --- |
| [Git for Windows](https://git-scm.com/install/windows) | 访问私有仓库和提交改动 |
| [.NET 10 SDK x64](https://learn.microsoft.com/en-us/dotnet/core/install/windows) | 编译 C#、运行单元测试和 WPF。只装运行时无法构建 |
| [Node.js 24 x64](https://nodejs.org/en/download/archive/v24.22.2) | npm、OpenSpec 和 Chrome 扩展。交接基线使用 Node.js 24.22.2、npm 11 |
| [OpenSpec CLI](https://github.com/Fission-AI/OpenSpec) | 本仓库用 1.16.0 校验，建议首次接手使用相同版本 |
| [Codex](https://developers.openai.com/codex/) | 在仓库根目录打开工作区，自动读取 [AGENTS.md](../AGENTS.md) |

若已配置 WinGet，可用下列命令安装缺少的 Git 和 .NET SDK。也可以从上表的官方页面下载安装程序。Node.js 选择 Windows x64 的 24.x 安装包。

```powershell
winget install --id Git.Git --exact --source winget
winget install --id Microsoft.DotNet.SDK.10 --exact --source winget
```

重新打开 PowerShell，检查工具和模板。下文使用 `.cmd` 入口，避免 PowerShell 的脚本执行策略拦截 npm 生成的启动脚本。

```powershell
git --version
dotnet --info
dotnet --list-sdks
dotnet new list wpf
node --version
npm.cmd --version
npm.cmd install --global "@fission-ai/openspec@1.16.0"
openspec.cmd --version
```

应能看到 x64 架构、10.0.x SDK、WPF 模板、Node.js 24.x 和 OpenSpec 1.16.0。如果找不到 `openspec.cmd`，用 `npm.cmd prefix --global` 确认全局安装位置在用户 PATH 中，重新打开终端。

Chrome 和 [Chrome for Testing](https://developer.chrome.com/blog/chrome-for-testing/) 在浏览器联调时使用。[Inno Setup](https://jrsoftware.org/isinfo.php) 在第 7 组打包时使用。第 1 组不需要真实日历账号、客户端 ID 或令牌。

## 2. 克隆并检查交接内容

使用有权访问私有仓库的 GitHub 账号。首次克隆时按 Git 的登录提示完成认证，不要把凭据写入远端地址。

```powershell
Set-Location $HOME
git clone https://github.com/onekyuu/ytiv.git
Set-Location .\ytiv
git status --short --branch
git log -1 --oneline
git ls-files -- AGENTS.md agent.md docs/PRD.md docs/windows-development.md openspec/config.yaml
openspec.cmd list --json
openspec.cmd validate --all --strict
openspec.cmd status --change add-windows-desktop
openspec.cmd instructions apply --change add-windows-desktop --json
```

使用已有检出时跳过克隆。先检查本地修改，在工作区干净且位于 `main` 时用 `git pull --ff-only` 更新。直接使用仓库中的 OpenSpec 配置，无需重新初始化。

- 五个入口文件都应可见。若文件缺失，先确认检出的是包含文档提交的 `main`，而非 `v0.2.0` 标签。
- 交接基线有三条变更，严格校验应全部通过。Windows 的 4/4 指提案、规格、设计和任务清单齐全。代码进度看 `instructions apply` 中的 `progress` 和未勾选任务。
- 第三阶段从 [1.1 工程搭建](../openspec/changes/add-windows-desktop/tasks.md#1-工程与共用测试数据)开始。第一、二阶段尚未归档，阅读相应的 `openspec/changes/` 目录。

## 3. 工程创建前的离线检查

在仓库根目录运行。首次安装依赖需要访问 npm 仓库或已有本地缓存，后面的样例检查与类型检查不访问真实日历。

```powershell
node -e "const fs=require('node:fs'); for(const name of ['domain-rules','chrome-protocol','calendars/google','calendars/outlook','calendars/notion','calendars/expected']) { JSON.parse(fs.readFileSync('fixtures/'+name+'.json','utf8')); console.log(name) }"
Push-Location .\extensions\chrome
try {
    npm.cmd ci --ignore-scripts --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw '扩展依赖安装失败' }
    .\node_modules\.bin\tsc.cmd --noEmit
    if ($LASTEXITCODE -ne 0) { throw '扩展类型检查失败' }
} finally {
    Pop-Location
}
git status --short
```

预期输出 6 个样例名，类型检查成功，干净检出中没有新增 Git 变更。现有 [扩展构建脚本](../extensions/chrome/package.json) 依赖 Unix 的 `cp`，Mac 联调用 Bash 和 Xcode。第 6.1 项完成之前，Windows 上先用上述类型检查，不能据此宣称完整浏览器联调通过。

## 4. 从第 1 组开始实施

先在 Codex 中打开仓库根目录，按 [交接任务](../agent.md#在新会话继续)启动。避免手工和代理重复生成同一工程。建议用独立分支，例如 `git switch -c codex/windows-desktop`。

| 计划落点 | 验收时要确认 |
| --- | --- |
| `apps/windows/Ytiv.Core` | 纯 `net10.0`，从固定时间、日程与有序模式得到唯一决策。单测不依赖 WPF、网络或当前桌面 |
| `apps/windows/Ytiv.Desktop` | [WPF](https://learn.microsoft.com/en-us/dotnet/desktop/wpf/overview/) 与 `net10.0-windows`，负责托盘、授权、调度、前台窗口与客户端状态 |
| `apps/windows/Ytiv.Host` | 本机宿主处理 Chrome 的输入输出及进程间转发，桌面端持有真实专注状态 |
| `apps/windows/tests` | 规则、适配器、宿主和显式启用的桌面交互测试 |

**下列命令在第 1.1 项创建解决方案和测试项目后使用。** [.NET 10 的解决方案命令](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-sln)默认生成 `.slnx`。以下假定 `apps/windows` 目录仅有一个解决方案，若有多个则指定实际文件名。

```powershell
Push-Location .\apps\windows
try {
    dotnet restore
    if ($LASTEXITCODE -ne 0) { throw '还原失败' }
    dotnet build --no-restore
    if ($LASTEXITCODE -ne 0) { throw '构建失败' }
    dotnet test --no-build
    if ($LASTEXITCODE -ne 0) { throw '测试失败' }
} finally {
    Pop-Location
}
```

确认测试日志中有预期的项目、用例名和数量。第 1.2 项补充 `fixtures/focus-timelines.json`，参考 [FocusCore 规则](../packages/FocusCore/README.md)和[现有样例](../fixtures/README.md)。Windows 上验证 .NET 结果，回到 Mac 后运行 `xcrun swift test --package-path packages/FocusCore` 检查相同输入。没有运行的端保留待验证记录。

## 5. 平台边界和联调

- **日历**　同一设备只使用一个来源。切换保留原授权和选择，切回有效账号不重复授权。Windows 支持 Google Calendar、Outlook 和 Notion 数据库定时页面。按[接口契约](../openspec/changes/add-cloud-calendar-sources/provider-contracts.md)和[来源切换规格](../openspec/changes/add-cloud-calendar-sources/specs/calendar-connections/spec.md)实现，使用 Windows 桌面回调和当前用户凭据保护。不要复制 Mac 的钥匙串或配置目录。
- **应用**　用专用测试编辑器验证最小化、未保存内容和恢复。窗口不可控时提示覆盖不足，保留输入法、系统认证和解除入口。真实长按、睡眠与登录测试需要交互式 Windows 会话。
- **Chrome**　保留现有扩展 ID 和[协议 v1](../extensions/chrome/README.md#本机协议)。计划由探测和长连接共同选择 Windows 宿主 `local.ytiv.windows`，Mac 继续使用 `local.ytiv.mac`。按 [Native Messaging 文档](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)检查当前用户注册。使用专用 Windows 账号和独立 Chrome 配置，浏览器数据目录不能隔离同一用户的注册表。
- **提交**　仅提交本次源码、工程、测试、合成样例和文档。按实际结果更新 OpenSpec 任务，再运行 `openspec.cmd validate --all --strict` 和 `git diff --check`。检查 `git status --short --untracked-files=all`，排除本机凭据、构建产物和个人设置。

[返回仓库首页](../README.md) · [第三阶段任务](../openspec/changes/add-windows-desktop/tasks.md)
