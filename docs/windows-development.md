# Windows 开发说明

第三阶段目标是在 Windows 11 x64 上独立运行 Ytiv。[第 1 组](../openspec/changes/add-windows-desktop/tasks.md#1-工程与共用测试数据)已建立解决方案、共享夹具与隔离测试工具。[第 2 组](../openspec/changes/add-windows-desktop/tasks.md#2-规则和解除)已实现离线规则和解除。第 3 组已接入 WPF 模式管理、常驻与解除窗口。第 4–7 组已接入云端日程、应用软拦截、Chrome 同步与[内测安装包](windows-installation.md)。验收状态见[任务清单](../openspec/changes/add-windows-desktop/tasks.md)。运行方式见[桌面入门](windows-desktop.md)，后续集成见[技术设计](../openspec/changes/add-windows-desktop/design.md)。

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

如果系统已有旧版 Node，而当前用户把 Node 24、npm 和 OpenSpec 并排安装在 `%LOCALAPPDATA%\Programs\ytiv-tools`，可仅为本次 PowerShell 会话优先使用该目录。以下命令也适用于解压到用户目录的 SDK。

```powershell
$tools = "$env:LOCALAPPDATA\Programs\ytiv-tools"
$sdk = "$env:LOCALAPPDATA\Programs\dotnet"
if (Test-Path "$tools\node.exe") { $env:Path = "$tools;$env:Path" }
if (Test-Path "$sdk\dotnet.exe") {
    $env:DOTNET_ROOT = $sdk
    $env:Path = "$sdk;$env:Path"
}
node --version
npm.cmd --version
openspec.cmd --version
dotnet --version
```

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
- 第三阶段按[任务清单](../openspec/changes/add-windows-desktop/tasks.md)和本次指定的任务组继续。第一、二阶段尚未归档，阅读相应的 `openspec/changes/` 目录。

## 3. 共享样例和扩展类型检查

在仓库根目录运行。首次安装依赖需要访问 npm 仓库或已有本地缓存，后面的样例检查与类型检查不访问真实日历。

```powershell
node -e "const fs=require('node:fs'); for(const name of ['focus-timelines','focus-reminders','domain-rules','chrome-protocol','calendars/google','calendars/outlook','calendars/notion','calendars/expected']) { JSON.parse(fs.readFileSync('fixtures/'+name+'.json','utf8')); console.log(name) }"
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

预期输出 8 个样例名，类型检查成功，干净检出中没有新增 Git 变更。继续执行 `npm.cmd --prefix extensions/chrome test` 检查 Node 构建、扩展 ID 与平台选择。Mac 联调需要 Bash 和 Xcode。

## 4. 还原、构建和测试

从仓库根目录执行。解决方案为 [Ytiv.slnx](../apps/windows/Ytiv.slnx)。首次还原需要 NuGet 包源或缓存。如果报 NU1100，先用 `dotnet nuget list source` 检查。没有可用源时可按本机策略配置官方源 `dotnet nuget add source https://api.nuget.org/v3/index.json -n nuget.org`。

```powershell
Push-Location .\apps\windows
try {
    dotnet restore
    if ($LASTEXITCODE -ne 0) { throw '还原失败' }
    dotnet build --no-restore
    if ($LASTEXITCODE -ne 0) { throw '构建失败' }
    dotnet test --no-build --logger "console;verbosity=detailed"
    if ($LASTEXITCODE -ne 0) { throw '测试失败' }
} finally {
    Pop-Location
}
```

| 项目（相对 apps/windows） | Debug 输出或检查项 |
| --- | --- |
| `Ytiv.Core` | `bin/Debug/net10.0/Ytiv.Core.dll`，纯规则库，包含唯一决策、快照、名单和会话解除 |
| `Ytiv.Desktop` | `bin/Debug/net10.0-windows10.0.19041.0/Ytiv.Desktop.exe`，WPF UI 4.3.0 双栏主窗口、模式和设置弹窗、托盘与解除 |
| `Ytiv.Host` | `bin/Debug/net10.0-windows/Ytiv.Host.exe`，校验扩展来源和二进制帧，连接当前用户会话的桌面管道 |
| `tests/Ytiv.Core.Tests` | 32 项，核对程序集依赖、规则和[共享样例](../fixtures/README.md)回放 |
| `tests/Ytiv.Offline.Tests` | 88 项常规测试（含第四阶段 6 项提醒测试）、1 项真实时钟测试，临时配置、合成响应、系统时钟、会话及登录启动边界 |
| `tests/Ytiv.TestPad` | `bin/Debug/net10.0-windows/Ytiv.TestPad.exe`，仅在内存中编辑测试文本 |
| `tests/Ytiv.Interactive.Tests` | 68 项，默认发现并跳过。67 项使用隔离窗口和菜单，另 1 项同时要求真实时长开关 |

四个测试程序集包含 24 项运行时引导测试。Windows 上预期默认通过 144 项，跳过 68 个交互用例与 1 个离线真实时钟用例。默认测试不启动桌面、请求授权、操作用户注册表或干预其他窗口。构建会从仓库根目录的 `fixtures` 复制样例到测试输出。修改样例后先重新构建再用 `--no-build`。回到 Mac 用 `xcrun swift test --package-path packages/FocusCore` 复验。详见[工程验证](../openspec/changes/add-windows-desktop/verification.md)、[规则验证](../openspec/changes/add-windows-desktop/rules-verification.md)及[桌面验证](../openspec/changes/add-windows-desktop/desktop-verification.md)。

同一来源持续复用一个 `FocusSchedule`。用 `Evaluate` 传入完整实例、按顺序排列的模式和当前绝对时刻，重复事件的每次实例使用独立稳定键。切换来源时新建调度器。调用解除方法前先更新日程，使用同一单调时钟提供 `elapsed`，按当前目标的规范应用标识或准确主机名查询许可。长按中断或用户取消时调用 `CancelRequest`。提前结束仅在用户确认时调用 `ConfirmEnd`，其返回值已包含重新选择的结果。

在独立的交互式 PowerShell 会话中，从仓库根目录显式运行。测试会短暂显示专用编辑器、隔离的状态窗口和托盘菜单，使用合成输入，向测试窗口投递 DPI 和按键消息。不要把开关写进用户或系统环境变量。

```powershell
$previous = $env:YTIV_INTERACTIVE_TESTS
try {
    $env:YTIV_INTERACTIVE_TESTS = '1'
    dotnet test apps/windows/tests/Ytiv.Interactive.Tests --no-build --logger "console;verbosity=normal"
    if ($LASTEXITCODE -ne 0) { throw '桌面交互测试失败' }
} finally {
    $env:YTIV_INTERACTIVE_TESTS = $previous
}
```

需要一起运行真实托盘计时测试时，在上面的独立进程中另设 `$env:YTIV_DURATION_TESTS='1'`，至少等待 90 秒。仅针对当前进程启用，退出该会话即清除。截图回放在 apps/windows 中运行，使用当前构建的窗口、临时配置与合成数据。只向自己的窗口投递 96、144 DPI 消息，系统设置保持原样。

```powershell
$env:YTIV_INTERACTIVE_TESTS = '1'
$env:YTIV_UI_SHOTS = (New-Item -ItemType Directory -Force bin/ui-shots).FullName
dotnet test tests/Ytiv.Interactive.Tests --no-build --filter FocusPreview
```

[改版验收记录](../openspec/changes/redesign-windows-desktop-ui/acceptance.md)列出回放范围和实机缺口。精简包生成后，可对本次构建的 `Ytiv.Desktop.exe` 传入 `--verify-ui`，仅创建临时空配置窗口，核对首帧、主题和图标布局后退出，成功返回 0。此入口不启动托盘、前台监控、注册和网络连接。仅本次改版后的程序识别该参数。

构建后核对 `git status --short --untracked-files=all`。工程、测试和合成夹具应受版本控制，`bin`、`obj`、`TestResults`、IDE 用户文件和本地 `*.local.json` 不入库。凭据和授权文件保存在仓库外，禁止把个人配置放进夹具目录。

### 精简版发布检查

在安装 .NET 10 SDK、Node 24、npm 和 PowerShell 7 的 Mac 或 Windows 上，从仓库根目录执行以下命令。

```powershell
npm --prefix extensions/chrome ci
pwsh -NoProfile -File apps/windows/installer/build.ps1 -StageOnly
```

脚本复跑扩展测试，以框架依赖的单文件方式分别发布两个 win-x64 程序，检查文件数量、架构和体积，并打印临时发布目录。桌面程序的 40 MiB 和宿主的 2 MiB 是防止意外带回运行时的构建检查值，升级依赖后需对照实测重新评估。Windows 还会检查版本并报告签名状态。

`-StageOnly` 只生成安装器输入。完整安装器与 SHA256 仍按[安装说明](windows-installation.md)在 Windows 上使用 Inno Setup 6.7.3 构建。请在干净账号分别验证缺少桌面运行时、仅安装 x86 或其他主版本时的提示，以及安装 x64 正式版后的启动、Chrome 探测与同步、升级和卸载。

### 运行时引导维护

在 Windows 上运行 `./apps/windows/installer/verify-startup.ps1 -Stage <发布目录>`，检查静默安装与卸载前置条件、无 SDK 环境变量时的隔离桌面首帧、Chrome 宿主空输入退出以及同名普通目录保护。用户目录运行时由构建或安装时创建的 `.ytiv-runtime` 联接定位。不要复制联接中的文件或将它们打入安装包。

安装前的 Ytiv.RuntimeSetup.exe 使用 Windows 11 内置的 .NET Framework 4.8 系列。安装器在写入前临时提取它，并保留一份供卸载时只读检测。主程序和宿主仍依赖系统的 .NET 10。离线测试用合成响应和替代签名、进程入口，不执行真实安装。

更新补丁时，查看[微软 10.0 发行元数据](https://builds.dotnet.microsoft.com/dotnet/release-metadata/10.0/releases.json)中正式版 windowsdesktop 的 win-x64 EXE。核对微软 HTTPS 地址、文件长度、SHA-512 和 Windows 上的 Authenticode 有效签名及微软组织名，更新 RuntimeGuide.cs 中的 Version、InstallerSize、Sha512 和独立测试中的地址。同步更新安装说明的下载量。禁止把下载文件加入仓库。

在 apps/windows 运行 `dotnet test tests/Ytiv.RuntimeSetup.Tests`。用可还原的 Windows 账号验证首次安装、已有运行时离线、静默缺失、拒绝提权、重启后继续、手动复检、升级和卸载。未验证的分支保留在[任务记录](../openspec/changes/reduce-windows-installer-size/tasks.md)。

## 5. 平台边界和联调

- **日历**　同一设备只使用一个来源。切换保留原授权和选择，切回有效账号不重复授权。Windows 支持 Google Calendar、Outlook 和 Notion 数据库定时页面。按[接口契约](../openspec/changes/add-cloud-calendar-sources/provider-contracts.md)和[来源切换规格](../openspec/changes/add-cloud-calendar-sources/specs/calendar-connections/spec.md)实现，使用 Windows 桌面回调和当前用户凭据保护。不要复制 Mac 的钥匙串或配置目录。
- **应用**　用专用测试编辑器验证最小化、未保存内容和恢复。窗口不可控时提示覆盖不足，保留输入法、系统认证和解除入口。真实长按、睡眠与登录测试需要交互式 Windows 会话。
- **Chrome**　保留现有扩展 ID 和[协议 v1](../extensions/chrome/README.md#本机协议)。由探测和长连接共同选择 Windows 宿主 `local.ytiv.windows`，Mac 继续使用 `local.ytiv.mac`。按 [Native Messaging 文档](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)检查当前用户注册。使用专用 Windows 账号和独立 Chrome 配置，浏览器数据目录不能隔离同一用户的注册表。
- **提交**　仅提交本次源码、工程、测试、合成样例和文档。按实际结果更新 OpenSpec 任务，再运行 `openspec.cmd validate --all --strict` 和 `git diff --check`。检查 `git status --short --untracked-files=all`，排除本机凭据、构建产物和个人设置。

## 6. 接入云端日程

仅在独立测试账号上联调。为启动桌面的进程提供下列环境变量，使用本机私有配置，不在仓库、测试输出、终端历史或截图中记录凭据。变更后从托盘完全退出再启动。离线测试不需要这些变量。

| 来源 | 注册、权限与回调 | Windows 配置 |
| --- | --- | --- |
| Google Calendar | 启用 Calendar API，设置同意屏幕与测试用户，注册[桌面应用](https://developers.google.com/identity/protocols/oauth2/native-app)。系统浏览器走授权码、PKCE S256、随机 state 和临时 `http://127.0.0.1:<端口>/`，请求离线访问。仅申请 `https://www.googleapis.com/auth/calendar.calendarlist.readonly` 与 `https://www.googleapis.com/auth/calendar.events.readonly`。 | `YTIV_GOOGLE_CLIENT_ID`，注册配置提供客户端 secret 时另设 `YTIV_GOOGLE_CLIENT_SECRET`。本机需要可用的回环端口。 |
| Outlook | 在 Entra 注册面向个人和工作或学校账号的移动及桌面公共客户端，配置 [MSAL.NET 系统浏览器回调](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/using-web-browsers) `http://localhost`。仅授予 Graph 委托 `Calendars.Read`，MSAL 附带身份范围及 `offline_access`。读取正文需要完整日历只读权限。 | `YTIV_MICROSOFT_CLIENT_ID`，无需客户端密钥。分别验证个人账号和组织租户同意策略。 |
| Notion | 创建仅启用读取内容的内部连接，向它共享目标数据库。在「设置与连接」→「选择日历来源…」输入数据库 ID 和内部连接令牌。按 [Notion 版本说明](https://developers.notion.com/reference/versioning)固定 `2026-12-01`。 | 一个数据源、一列日期、可选一列富文本备注，自动使用标题列。只查询已共享且起止均明确的定时页面。 |

按「连接并读取目录」，按 ID 区分同名日历，Google 和 Outlook 支持同一账号多选。Notion 读取数据源结构后按属性 ID 绑定，列改名保留，删除或类型变化后重选。仅用 [POST 查询接口](https://developers.notion.com/reference/query-a-data-source)分页读取选定列。不枚举 Notion Calendar 聚合视图，不复制视图筛选，不推算未生成的重复模板，不将状态列视作取消。纯日期、单时刻、无效区间和回收站页面均忽略。

「确认使用」保存后切换，在「设置与连接」开启「按日历自动专注」。切回时先恢复凭据和目录，确认之前只验证目标，取消保留原专注。授权被明确拒绝后，重新读取目录可发起重连。更换账号请先断开该来源。「立即刷新」遵守限流等待，检查上次成功时间和错误提示。响应不完整时缩小数据源后重试。授权失效立即解除并提示重连，临时网络故障最多延续当前实例至原结束或最后成功后十分钟中较早者。

连接元数据与联动开关在 `settings.json` 内一起原子保存，凭据按独立连接 ID 用 [DPAPI CurrentUser](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) 保护，位于 `%LOCALAPPDATA%\Ytiv\credentials`。备份不含凭据。关闭联动保留连接，断开只删除所选本机连接，服务端授权需到提供商处管理。不得提交本机目录、日程正文或原始响应。

[第 4 组验证记录](../openspec/changes/add-windows-desktop/cloud-verification.md)列出合成验证与待测边界。真实账号保留在第二阶段 8.2–8.5 及 Windows 8.2。

[返回仓库首页](../README.md) · [第三阶段任务](../openspec/changes/add-windows-desktop/tasks.md)

## 7. 联合回放

从仓库根目录在独立 PowerShell 会话中执行。默认离线套件还包含两个隔离客户端读取同一 Google 合成响应的回放。真实时钟测试需额外启用，持续约 272 秒。只在当前进程内设置环境变量。

```powershell
$env:YTIV_DURATION_TESTS = '1'
dotnet test apps/windows/tests/Ytiv.Offline.Tests --filter SystemClockGrantAndEarlyEnd
Remove-Item Env:YTIV_DURATION_TESTS
```

不改宿主注册时可用以下浏览器回放。为测试下载 Chrome for Testing，使用独立临时用户目录，临时复制的扩展只替换本机消息端口。测试读取共享协议，保留原 worker、网站规则和拦截页。不要与 Mac 真实宿主测试开关同时使用。

```powershell
$env:PLAYWRIGHT_BROWSERS_PATH = Join-Path (Get-Location) 'apps\windows\bin\test-browsers'
Push-Location extensions/chrome
try {
    .\node_modules\.bin\playwright-core.cmd install chromium --no-shell
    if ($LASTEXITCODE) { throw '测试浏览器安装失败' }
    $env:YTIV_TEST_PORT = '1'
    npm.cmd run test:browser
    if ($LASTEXITCODE) { throw '隔离浏览器回放失败' }
} finally {
    Remove-Item Env:YTIV_TEST_PORT -ErrorAction SilentlyContinue
    Remove-Item Env:PLAYWRIGHT_BROWSERS_PATH
    Pop-Location
}
```

实际 Windows 宿主注册、Mac 和双设备验收范围见[联合验证](../openspec/changes/add-windows-desktop/acceptance-verification.md)。
