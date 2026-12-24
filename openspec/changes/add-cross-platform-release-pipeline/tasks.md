# Tasks

## 1. 检查与版本

第四阶段发布任务。依赖现有两端打包脚本和 Windows 精简版规格。每项新行为先通过公开入口验证失败，再实现并回归。记录测试名、执行命令、首次失败原因和通过结果。工具配置和联合验收按各自检查项验证。

- [x] 1.1 核对本地与执行器工具链，记录 Xcode、XcodeGen、Node、OpenSpec、.NET SDK 和 Inno Setup 版本，验证锁文件、干净检出与依赖还原。
- [x] 1.2 用合成分支、PR、手动和标签事件先测触发范围及最小权限，再配置 ci.yml 及可复用检查。未受信任 PR 不得获得发布写权限或凭据（R01）。
- [x] 1.3 先用失败、零发现和显式跳过的测试报告验证检查结果，再接入 Swift、Xcode、.NET 离线测试、Chrome 类型与测试、OpenSpec 严格校验，区分未执行范围（R01、R04）。
- [x] 1.4 先测正式、预发布、格式错误及数字版本冲突的标签，再实现版本映射和打包参数，核对 Mac、Windows、扩展实际版本，保证工作树不被改写（R03、R04）。

## 2. 双平台打包

- [x] 2.1 先测缺少任一架构、宿主、扩展图标或校验文件时拒收，再由 macOS 执行器调用 package.sh，复验 DMG、签名状态和 SHA256（R02–R04）。
- [x] 2.2 先测混入运行时、仅生成 StageOnly、宿主或扩展缺失时拒收，再由 Windows 执行器调用 build.ps1，核对 x64 精简安装器、扩展、签名状态和 SHA256（R02–R04）。
- [x] 2.3 用同提交、跨提交、缺件和被改写的合成产物先测汇总，再实现 build.yml 手动及复用入口。复核最终文件名、内容和校验文件，手动构建不创建 Release（R02、R04）。
- [x] 2.4 保留 macOS 磁盘镜像工具的错误输出，区分创建、校验、挂载和内容检查，验证无效镜像仍拒收。

## 3. 发布草稿和验收

- [x] 3.1 先用模拟发布接口验证单端失败、非版本事件和不可信标签均无写入，再接入 release.yml 的标签触发、检查依赖和最小写权限（R04、R05）。
- [x] 3.2 先测正式版和测试版草稿的四项附件、预发布标志、依赖及签名说明，再实现草稿创建和上传，验证不会自动公开（R05）。
- [x] 3.3 先测中断、并发、重复运行、移动标签及已发布版本，再实现同标签串行、补传和冲突保护（R06）。
- [ ] 3.4 在获授权的测试仓库回放 PR、手动构建、测试标签与故障重试。下载并验证两个安装包及校验文件，确认草稿保持未公开，日志和附件不含敏感数据。
- [x] 3.5 更新发布说明，列明手动触发、标签格式、校验、草稿审核、失败恢复和回退步骤。关联 Windows 运行时引导及双端实机验收记录，缺环境的项目保持未勾选。

## 验证记录

### 本地环境及复跑入口

Xcode 26.2（17C52）、XcodeGen 2.44.1、Node 24.22.2、OpenSpec 1.16.0、.NET SDK 10.0.405、PowerShell 7.6.11、actionlint 1.7.9。Inno Setup 6.7.3 下载件 SHA256 与固定值一致，未在 Mac 上运行。CI 使用已提交的 Xcode 工程。

在仓库根目录运行以下命令，实际用例见 [.github/tests](../../../.github/tests/)。工作流静态检查和 18 项本地测试通过。测试使用明确的合成提交、临时文件和模拟发布接口。

```sh
npm --prefix .github ci --ignore-scripts
npm --prefix .github run validate
npm --prefix .github test
actionlint .github/workflows/*.yml
npm --prefix extensions/chrome ci --ignore-scripts
npm --prefix extensions/chrome test
```

| 任务 | 用例、首次失败和复验 |
| --- | --- |
| 1.1 | 临时干净目录按锁文件还原 Node 依赖，.NET 解决方案交叉编译通过。三种托管执行器复验见下方记录 |
| 1.2 | workflows.test.mjs 的 branch pushes、manual and called builds 和 only the protected tag 初次缺少事件和权限声明。补齐三条工作流后验证 PR、手动和受保护标签的权限与依赖 |
| 1.3 | results.test.mjs 初次未拒绝空报告、失败或全跳过。用真实 TRX 发现一项跳过但汇总 notExecuted 为零，改为核对用例结果后正确报告通过 6 项、跳过 1 项。真实 Swift 34 项、Xcode 128 项通过及 2 项跳过、引导程序 22 项均已正确解析 |
| 1.4 | version.test.mjs 初次未拒绝异常标签，扩展版本仍为 0.2.0。模拟 v0.4.0-beta.7，核对 Mac 0.4.0 构建 7、扩展 0.4.0.7。初次引导程序仍为旧版，统一参数后核实三个 Windows EXE 均为 0.4.0-beta.7 和 0.4.0.7 |
| 2.1 | artifacts.test.mjs 初次没有拒绝错误扩展身份或摘要。用缺架构、缺宿主、缺图标的临时副本执行 verify-release.sh 均拒绝。模拟标签运行 bash apps/macos/scripts/package.sh，实际通用 DMG 挂载、签名、宿主和重命名后 SHA256 通过，大小 3,117,237 字节 |
| 2.2 | Windows requires the real installer 初次接收了伪造的非 EXE。增加原生校验和 PE 检查。verify-payload.ps1 拒绝缺宿主与旧自包含包。运行 pwsh -File apps/windows/installer/build.ps1 -StageOnly 通过，不代表 Windows 安装器编译通过 |
| 2.3 | collect exactly four 与 a missing or modified package 初次未汇总或未拒绝混包。补上同提交、同运行、版本、大小、清单和摘要校验。复现 Windows 大写摘要失败后仅忽略摘要大小写，保持文件名严格一致 |
| 3.1 | reject untrusted events 首次对非标签事件产生写入。验证未受保护、非推送、错误标签或仅单端附件均无写入 |
| 3.2 | create only a draft 首次没有草稿标记。模拟正式和测试版本均仅创建带对应标记、四个附件及安装说明的草稿 |
| 3.3 | resume a partial upload 和 refuse moved tags 初次重复创建且未拒绝冲突。复验中断补传、并发串行配置、重复运行、提交变化、标签移动、已公开及同名附件冲突 |
| 3.4 | 已在项目仓库运行 PR 和手动构建。尚未在授权测试仓库回放标签发布及上传失败重试，未创建真实发布 |
| 3.5 | 已核对[发布说明](../../../docs/release.md)、本地打包入口、版本映射及待验收链接 |

### macOS 磁盘镜像诊断

用 `bash apps/macos/scripts/verify-dmg.sh "$image"` 校验非空的纯文本测试文件。原脚本退出码为 1，合并标准输出和错误输出后日志为空。去掉 `hdiutil` 的静默选项后，退出码仍为 1，日志包含 `hdiutil: verify failed` 和失败行号。用合成配置制作的有效镜像复验，校验、只读挂载、应用检查和卸载均通过。两个脚本通过 `bash -n` 和 ShellCheck，`npm --prefix .github test` 通过 28 项。

### Windows 首次托管打包回归

- `gh workflow run build.yml --ref main -f tag=v0.4.0-beta.1` 的[首次运行及重试](https://github.com/onekyuu/ytiv/actions/runs/50580267278)先后在 `LocalSessionSupportsTwoClients` 连接超时、`FullRelayReturnsCurrentSnapshotAndRejectsStaleUnlock` 首次同步返回 1。将两组使用真实管道的测试放入不与其他集合并行的 xUnit 集合，保留双客户端并发、全部断言和产品超时。
- [后续运行](https://github.com/onekyuu/ytiv/actions/runs/50580701905)通过 CI，Windows 安装 Inno Setup 后因 ISCC.exe 的文件版本为 0.0.0.0 而误判。保留下载 SHA256 校验，使用 `ISCC /O- -` 从标准输入执行无输出的最小编译，按预处理器的 `DecodeVer(Ver)` 核验实际引擎 6.7.3。
- [修复分支首次打包](https://github.com/onekyuu/ytiv/actions/runs/50581677750)确认引擎版本为 6.7.3，三个程序版本正确。安装器编译成功后，原始字符串比对在 build.ps1 中失败。Inno Setup 的 [SetupLdr 版本资源](https://github.com/jrsoftware/issrc/blob/is-6_7_3/Projects/Res/SetupLdr.version.rc)使用定长空格占位。比较时仅去除安装器 ProductVersion 和 FileVersion 的尾部空格，严格保留预发布后缀和四段数字校验。
- [第二轮验证](https://github.com/onekyuu/ytiv/actions/runs/50582102808)中三种托管执行器的 CI 和两端打包通过。Windows 引擎 6.7.3、产品版本 0.4.0-beta.1、数字版本 0.4.0.1，安装器未签名，大小 6,687,308 字节。两轮均通过 Windows 管道测试，未修改产品超时或跳过用例。安装与提权仍需实机验收。
- 汇总首次因已有 packages/FocusCore 而报 EEXIST。运行 `npm --prefix .github test`，`combine CLI isolates the four downloads from the existing packages tree` 复现相同问题，`upload consumes the directory returned by the combine step` 缺少步骤输出。改为在 RUNNER_TEMP 中创建独立目录并通过 GITHUB_OUTPUT 传给上传步骤，20 项通过，汇总目录仅含两端安装包及校验文件。
