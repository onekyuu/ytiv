# Tasks

## 1. 精简发布

- [x] 1.1 在原始发布目录先测桌面和宿主体积、架构与唯一文件，再改用框架依赖单文件并复核扩展资源。
- [ ] 1.2 检查安装器压缩及运行时前置条件，验证缺失、错误版本或架构时暂停写入，已有兼容运行时直接继续。沿用下方验证记录，补齐 Windows 实机检查（S02、S03）。
- [x] 1.3 更新安装和开发说明，记录压缩样本、构建及规格校验。

## 1A. .NET 10 桌面运行时引导安装

第四阶段新增，完成检测后执行。每项记录测试名、命令、首次行为失败和回归结果。保留已完成的 1.1、1.3 和原始测量记录。

- [x] 1A.1 先从安装和升级入口模拟已安装、仅 x86、普通运行时、其他主版本及预览版，断言仅缺失时展示三种选择，取消和静默失败均零下载，再实现授权分支（S02、S03、S05）。
- [x] 1A.2 先测用户同意后的下载请求仅命中指定微软来源和 x64 正式版，断网或异常重定向不执行文件，再接入版本元数据、下载、重试和临时文件清理（S04、S06）。
- [x] 1A.3 先测篡改文件、错误签名和非微软发布者均无法启动安装程序，再实现 SHA-512 和签名验证，使用有效样例验证只启动一次（S04、S06）。
- [x] 1A.4 先测自动或手动安装后仅复检成功时继续一次，模拟成功返回但仍缺依赖时禁止写入，再接入复检和原安装流程（S04、S05、S07）。
- [x] 1A.5 先测提权取消、失败和需重启返回时不替换旧版、不强制重启，再实现错误提示、恢复入口和清理（S07）。
- [x] 1A.6 先测卸载时依赖缺失不下载、不清除用户数据，已有依赖时正常清理且保留 .NET，再分离卸载处理（S08）。
- [x] 1A.7 更新安装、升级、卸载和构建说明，核对手动入口、静默行为、官方版本及摘要更新步骤。区分 Ytiv 安装包体积与首次额外下载量。

## 1B. 用户目录运行时

- [x] 1B.1 先在用户目录已装 x64 双框架时复现静默检查拒绝与直接启动失败，再验证同根检测、桌面首帧、宿主启动和目录联接回退。完整安装生命周期仍在 2.1、2.2 单独验收。

在 apps/windows 运行 `./installer/verify-startup.ps1 -Stage <发布目录>`，首次安装与卸载检查均返回 1，桌面与宿主都返回 -2147450749。加入用户目录检测后，前两项通过，两个 EXE 仍找不到运行时，同名普通目录保护用例也未通过。为单文件入口增加应用相对搜索路径和本机联接后，执行 `./installer/build.ps1` 并复跑上述命令，四个入口和同名目录保护均通过。子进程中移除 DOTNET_ROOT 系列变量并清除开发工具路径。桌面仅验证隔离首帧，宿主用合法扩展来源和空输入，未进行真实浏览器同步。

`dotnet test tests/Ytiv.RuntimeSetup.Tests --no-restore` 中 DoesNotCombineFrameworksFromDifferentRoots 首次误判为 Ready，同根校验后通过。FailedUpgradeRestoresPreviousLinkAndCleanupLeavesSharedFiles 用合成目录核对失败恢复、更新和清理。最终 Windows 24/24 通过。本机 .NET 10.0.16 x64，未在日常账号安装、升级或卸载。

## 2. 联合验收

- [ ] 2.1 在 Windows 11 x64 用 Inno Setup 编译并核对实际大小、版本与 SHA256，分别验证缺依赖、正常安装、旧版升级、宿主同步和卸载。
- [ ] 2.2 在可还原的 Windows 11 x64 测试环境验收首次同意安装并继续、已有依赖离线安装、取消提权、手动安装后复检及升级失败回退。保留脱敏结果，缺环境时不勾选。

## 验证记录

### 1.1 真实发布产物

在同一台 Apple 芯片 Mac 上使用 .NET SDK 10.0.405 和 PowerShell 7.6.11。对照组为第四阶段同一份桌面和宿主代码，使用旧脚本的 `--self-contained true`、单文件和原生库内嵌选项。以下在 apps/windows 目录执行。

1. `pwsh -NoProfile -File installer/verify-payload.ps1 -Stage <原发布目录>` 首次报两个程序均超过精简版体积检查值。桌面 201,721,329 字节，宿主 73,552,901 字节，两个运行配置均包含内置框架。
2. `pwsh -NoProfile -File installer/build.ps1 -StageOnly` 切换为框架依赖单文件，扩展测试 12/12，架构与单文件检查通过。对输出的 Stage 复跑 verify-payload.ps1 通过。桌面 28,882,343 字节，宿主 179,231 字节。核对两个 EXE 内嵌 runtimeOptions，桌面引用 Microsoft.NETCore.App 和 Microsoft.WindowsDesktop.App 10.0.0，宿主引用 Microsoft.NETCore.App 10.0.0。Chrome 目录 15 个文件与构建产物逐字节一致。
3. `file` 确认桌面与控制台宿主均为 x86-64 Windows PE。Mac 未运行 Windows 的版本资源和 Authenticode 检查，保留 Windows 构建脚本中的原检查。

### 1.2 安装前提

用 PowerShell 的 Get-Content 检查 Ytiv.iss，原脚本缺少整体压缩、安装与卸载前置检查，两个运行时名称均未出现。新增声明后复查通过。仅核对了配置和调用路径。需在 Windows 实测缺少 .NET、只有普通运行时、仅 x86、其他主版本、预览版、正常 x64 两种框架的结果，未勾选本项。

### 1.3 体积和文档

两个程序合计从 262.52 MiB 降至 27.72 MiB，减少约 89.4%。将两份 EXE 和 Chrome 放在安装目标布局中执行 `7zz a -t7z -m0=lzma2:d=64m -mx=7 -ms=on -mmt=2 Ytiv-win-x64-payload.7z Ytiv.Desktop.exe Ytiv.Host.exe Chrome`，17 个文件共 29,106,753 字节，压缩为 4,530,815 字节（4.32 MiB）。`7zz t` 和 `shasum -a 256 -c` 通过。样本不含安装器引导和卸载代码，不能作为 Windows 安装器大小或实际安装验收。已更新 README、Windows 安装和开发说明。仓库根目录 `git diff --check` 和 `openspec validate --all --strict` 通过。

### 1A 运行时引导

在 apps/windows 使用 `dotnet test tests/Ytiv.RuntimeSetup.Tests --no-restore`。依次复跑，最终 22/22 通过。测试在 Mac 的 .NET 10 上编译同份引导逻辑，系统检测、网络、签名和进程由隔离替身提供。

| 任务 | 首次行为失败与回归 |
| --- | --- |
| 1A.1 | ExistingRuntimeSkipsPrompt、MissingOrWrongRuntimeRequiresConsent 初次返回缺失，未区分现有运行时和交互取消。仅检查 x64 列表，普通运行时、其他主版本及预览版均不能直接通过。5 项通过 |
| 1A.2 | DownloadOnlyAfterConsentAndNoRedirects 初次同意后没有请求。限制固定地址和大小，关闭自动跳转，断网或重定向不执行。7 项通过 |
| 1A.3 | OnlyVerifiedMicrosoftInstallerRuns 初次没有校验和启动。加入文件锁、摘要和签名，11 项通过。对照真实证书发现通用名为 .NET，使用真实字段复现拒绝后改为验证微软组织名，相关回归通过 |
| 1A.4 | RecheckBeforeContinuation 初次手动流程未调用、自动返回成功即放行。补上复检后 15 项通过 |
| 1A.5 | InterruptedInstallNeverContinues 初次取消和重启被当成普通失败。分支区分后 20 项通过 |
| 1A.6 | UninstallOnlyChecksDependencies 初次卸载仍进入下载分支。分离只读检测后 22 项通过 |
| 1A.7 | 已更新文档。微软 10.0.16 官方文件 60,025,416 字节，实际 SHA-512 匹配发布元数据。仅检查文件及证书字段，未在 Mac 上运行 Windows 安装程序 |

`dotnet build installer/RuntimeSetup -c Release` 交叉编译零错误，`pwsh -File installer/build.ps1 -StageOnly` 含扩展测试 12/12 和引导程序构建通过。上方压缩样本为引导集成前的测量。Inno Setup 编译、真实 Authenticode、UAC、仅 x86 的机器与安装生命周期仍须按 1.2、2.1、2.2 实测。
