# Windows 第 1 组验证记录

环境为 Windows 11 x64（22621）、.NET SDK 10.0.405、Node 24.24.0、npm 11.21.3、OpenSpec 1.16.0。以下 .NET 命令从 `apps/windows` 执行，其余从仓库根目录执行。只使用合成数据。

## 1.1 工程和测试发现

- `dotnet --info`、`dotnet --list-sdks`、`dotnet new list wpf` 确认 x64 SDK、桌面运行时和 WPF 模板。首次还原因无包源报 NU1100，补充官方 NuGet 源后恢复。工具搭建按检查项验收，环境错误不计入行为测试。
- `dotnet restore`、`dotnet build --no-restore` 构建 Core、Desktop、Host 和 Core.Tests，0 警告、0 错误。`dotnet test --no-build --logger "console;verbosity=normal"` 发现并通过 `CoreLoadsWithoutDesktopOrNetworkDependencies`（1/1）。纯 net10.0 测试进程加载规则库，核对无平台标记及桌面、注册表、网络程序集直接引用。尚无业务规则，未启动桌面或宿主。
- 六份既有 JSON 解析成功。在 `extensions/chrome` 执行 `npm.cmd ci --ignore-scripts --no-audit --no-fund` 和 `.\node_modules\.bin\tsc.cmd --noEmit` 成功。未做浏览器联调。

## 1.2 共享输入与预期

- .NET 的 `SharedCasesHaveInputsAndExplicitExpectations` 用 `dotnet test --no-restore --filter SharedFixtureTests --logger "console;verbosity=detailed"`，Swift 的 `testSharedCasesHaveInputsAndExplicitExpectations` 用 `swift test --package-path packages/FocusCore --filter SharedFixtureTests`。本机在 WSL Ubuntu 24.04 的 Swift 6.0.3 上另传 `--scratch-path "$root/build" -Xswiftc -sdk -Xswiftc "$root/sysroot"`，隔离临时工具链和开发头文件。编译器对临时 SDK 元数据、libc 自动发现有警告，显式指定头文件和链接路径后测试实际运行。
- 空数组基线两端均因计数 (0, 0, 9, 11) 与预期不符失败。按 W08–W10 手写交叠、同级、相邻、编辑和许可边界，复用既有域名和协议，去掉筛选回归，两端均报告 5 条时间线、20 步、9 个域名案例和 11 条协议消息。.NET 2/2、Swift 31/31 通过。
- 本项只确认读取、案例数与基本结构。逐步运行规则并比对预期归 2.9，未在 macOS 上复验。

## 1.3 隔离测试资源

离线项目用 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter <名称片段>` 逐项验证，去掉筛选复跑。首次还原和临时目录搭建用 `dotnet test tests/Ytiv.Offline.Tests`。

| 测试 | 首次结果和验证 |
| --- | --- |
| ConfigIsPrivateToEachRunAndRemovedOnDispose | 目录搭建检查。写入一个临时目录的合成配置在另一个不可见，释放前者后文件消失，后者仍存在 |
| ClockAdvancesWithoutSleeping | 推进 29 秒后首次仍为 0，更新 UTC 和计时后通过 |
| WallClockChangeDoesNotExtendElapsedTime | 回拨后计时首次为 −1 小时，独立保存累计时间后仍为 30 秒，通过 |
| CalendarResponsesMatchSharedInstances | 按 Google、Outlook、Notion 顺序逐个添加输入，每次新路由先报「未配置的离线请求」。分别映射到共享文件后，实例与 expected.json 一致，项目回归依次通过 5、6、7 项 |
| UnconfiguredAuthorizationNeverLeavesTheHandler | 隔离检查。自定义 HttpMessageHandler 无网络后备，模拟授权请求在本地抛错 |
| TestPadKeepsUnsavedTextAcrossHideAndShow | 默认发现并跳过。显式启用后首次窗口内容为 null，添加内存文本框后隐藏再显示保留合成文字，1/1 通过 |

交互命令为 `dotnet test tests/Ytiv.Interactive.Tests --logger "console;verbosity=normal"`，仅在独立 PowerShell 进程显式设置 `$env:YTIV_INTERACTIVE_TESTS='1'`。仅显示、不激活专用编辑器窗口，结束时关闭。未验证跨进程最小化、恢复或长按。

默认解决方案回归 7 个项目构建成功，规则 2 项、离线 7 项通过，交互 1 项按设计跳过。核对默认用例的调用路径，未引入授权、用户注册表或前台窗口操作，未启动桌面和宿主。此检查限定于项目代码，未跟踪系统或测试运行器内部调用。

## 1.4 干净检出与忽略规则

- 在本机临时克隆内建立仅含基线和本次源码、测试、样例及文档变更的快照，经 `git diff --cached --check` 后再次本地克隆。未提交工作分支。构建前后 `git status --short --untracked-files=all` 均为空。使用本机已有包缓存，未模拟新用户。
- 按[开发说明](../../../docs/windows-development.md)第 3、4 节执行。7 份 JSON 可解析，扩展依赖安装和类型检查通过。`dotnet restore`、`dotnet build --no-restore` 还原并构建 7 个项目，0 警告、0 错误。`dotnet test --no-build --logger "console;verbosity=detailed"` 发现 3 个程序集，通过 9 项、按设计跳过 1 项、失败 0 项。夹具计数仍为 (5, 20, 9, 11)。
- `git ls-files --error-unmatch` 确认工程、测试和夹具可追踪。`Test-Path` 核对 Core DLL、Desktop、Host 和 TestPad EXE 的 Debug 输出。`git check-ignore -v` 核对输出、obj、.vs、TestResults、.env.local、client_secret 示例路径及 Windows 下的 *.local.json、*.dpapi、*.pfx、*.publishsettings，均命中预期规则。未创建真实凭据。
