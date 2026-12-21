# 双平台构建与发布

[CI](../.github/workflows/ci.yml) 检查分支推送和 PR。[Build installers](../.github/workflows/build.yml) 生成双平台安装包。[Prepare draft release](../.github/workflows/release.yml) 只为受保护的新版本标签准备草稿。公开发布由维护者确认。

## 首次配置

1. 将工作流合入默认分支，确认仓库允许使用 GitHub Actions、macOS 和 Windows 执行器，以及本仓库引用的 GitHub 官方 Actions。
2. 在仓库的标签规则集中保护 `v*`，限制创建者，并禁止随意移动或删除发行标签。标签必须指向已审核的提交。工作流使用 `github.ref_protected` 检查，未受保护的标签会跳过发布。不要为测试放宽正式仓库规则。
3. 确认仓库策略允许草稿任务使用 `GITHUB_TOKEN` 的 `contents: write`。CI 和构建只读，不需要个人访问令牌。禁止把日历凭据、真实测试账号、解锁理由或本机配置写入工作流。

## Google 日历客户端配置

维护者在 Google Cloud 启用 Calendar API，配置同意屏幕、两项日历只读权限及测试用户，按平台分别注册桌面客户端。将两个公开 ID 填入 GitHub Actions 仓库变量。不要填写网址、客户端密钥、账号凭据或下载的 JSON 文件。

| 仓库变量 | 原生打包步骤 | 产物核验 |
| --- | --- | --- |
| `YTIV_GOOGLE_MACOS_CLIENT_ID` | macOS | 核对应用包与挂载 DMG 中的 `YtivGoogleClientID` |
| `YTIV_GOOGLE_WINDOWS_CLIENT_ID` | Windows | 核对单文件桌面 EXE 中的 `YtivGoogleClientID` 程序集元数据 |

手动构建与标签构建均只在各自打包步骤传入 `YTIV_GOOGLE_CLIENT_ID`。本地打包使用同名环境变量。正式版本缺少 ID、提供的格式错误或产物不匹配时终止。开发和 Beta 构建可缺省。客户端 ID 本身没有平台标记，轮换时需在 Google Cloud 对照两个客户端的名称核对变量值。

用独立测试账号分别检查两端首次授权、取消、多选日历、重启续期和撤销授权，确认日程内容未改变。仅记录脱敏结果。

## 日常检查与手动内测

在 Actions 中选择 **Build installers → Run workflow**，选择要构建的分支或标签，填写版本，例如 `v0.4.0-beta.7`。输入只用于本次打包，不会创建 Git 标签或 Release。核对运行的提交 SHA，下载名为 `Ytiv-<标签>-<提交 SHA>` 的汇总产物。`native-mac` 和 `native-windows` 是同一次运行的中间产物，包含来源记录。

- Linux 检查 OpenSpec、流程测试、扩展类型和测试。macOS 运行 Swift 和 Xcode 测试。Windows 构建解决方案并按测试程序集核对结果。
- 运行摘要标明通过和跳过项。必须执行的套件零发现、全部跳过、测试失败或未生成报告均会阻止打包。Windows 交互测试允许全部显式跳过。真实日历、提权、通知和前台场景需单独验收。
- 使用 Node 24.22.2、OpenSpec 1.16.0、Xcode 26.2、.NET SDK 10.0.405 和 Inno Setup 6.7.3。原生脚本保留本地调用方法。Xcode 工程已提交，CI 不重新生成。修改工程仍先编辑 project.yml，并在 apps/macos 执行 `xcodegen generate`，本地核对版本为 2.44.1。

## 标签和版本

发布时由维护者为已验证的提交创建并推送新标签。接受 `vX.Y.Z` 和 `vX.Y.Z-beta.N`，前三段为 0 至 65534 的十进制整数，不带多余前导零，N 为 1 至 9998。不要重用已发布的版本号。

| 标签示例 | Mac 短版本 / 构建号 | Chrome 和 Windows 数字版本 | Windows 产品版本 |
| --- | --- | --- | --- |
| v0.4.0-beta.7 | 0.4.0 / 7 | 0.4.0.7 | 0.4.0-beta.7 |
| v0.4.0 | 0.4.0 / 9999 | 0.4.0.9999 | 0.4.0 |

数字版本在同一基础版本内按测试顺序递增，正式版排在最后。工作流通过环境和构建参数注入版本，只改临时编译产物。测试标签会标为预发布。推送版本标签后，两端都重新构建，禁止混用此前手动生成的文件。

## 核验和公开

草稿必须包含两个安装包及其同名校验文件。以测试版为例，在下载目录运行以下命令并确认校验成功。

```sh
shasum -a 256 -c Ytiv-0.4.0-beta.7-macOS.dmg.sha256
```

```powershell
$file = 'Ytiv-0.4.0-beta.7-win-x64.exe'
if ((Get-FileHash $file -Algorithm SHA256).Hash -ne (Get-Content "$file.sha256").Split(' ')[0]) {
    throw '安装包校验失败'
}
```

核对草稿对应的标签、提交、预发布状态、实际安装包大小和变更说明。Mac 当前采用本地临时签名，未公证。Windows 精简版未签名，缺少系统依赖时使用[运行时引导](windows-installation.md)。公开前复核 [Windows 安装验收](../openspec/changes/reduce-windows-installer-size/tasks.md)、[专注提醒](../openspec/changes/add-focus-end-notifications/tasks.md)、[浏览器联调](../openspec/changes/refine-chrome-focused-tab-blocking/tasks.md)和[云端账号限制](../openspec/changes/add-cloud-calendar-sources/acceptance.md)，写清仍未覆盖的范围。确认无误后在 GitHub 手动公开。

## 失败处理

- 构建、包内版本、来源或摘要检查失败时不写 Release。先检查对应 job 的错误和跳过项，再重跑失败任务。禁止用 StageOnly 文件或单独的桌面程序充当安装器。
- 上传中断时优先在原运行中重跑失败的草稿任务。保留草稿正文中的来源标记。已有附件摘要相同会跳过，只补缺件。重建的二进制可能不同，遇到冲突请人工核实，不覆盖原附件。
- 草稿已公开、标签移动或来源不明时停止。若已发布的版本需回退，保留原标签和校验记录，按[Mac](macos-development.md)和[Windows](windows-installation.md)说明恢复兼容旧版，修复后使用新标签。
- 在具备授权的独立测试仓库回放 PR、手动构建、保护标签及失败重试。确认只有草稿任务能写入，草稿保持未公开，日志和附件不含个人数据。

在仓库根目录执行 `npm --prefix .github ci --ignore-scripts`、`npm --prefix .github test`、`npm --prefix .github run validate` 和 `actionlint .github/workflows/*.yml` 可复查本地流程。模拟发布测试不调用真实发布接口。
