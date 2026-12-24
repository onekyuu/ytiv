# 双平台构建与发布

[CI](../.github/workflows/ci.yml) 检查分支推送和 PR。[Build installers](../.github/workflows/build.yml) 生成双平台安装包。[Prepare draft release](../.github/workflows/release.yml) 只为受保护的新版本标签准备草稿。公开发布由维护者确认。

## 首次配置

1. 将工作流合入默认分支，确认仓库允许使用 GitHub Actions、macOS 和 Windows 执行器，以及本仓库引用的 GitHub 官方 Actions。
2. 在仓库的标签规则集中保护 `v*`，限制创建者，并禁止随意移动或删除发行标签。标签必须指向已审核的提交。工作流使用 `github.ref_protected` 检查，未受保护的标签会跳过发布。不要为测试放宽正式仓库规则。
3. 确认仓库策略允许草稿任务使用 `GITHUB_TOKEN` 的 `contents: write`。CI 和构建只读，不需要个人访问令牌。禁止把日历凭据、真实测试账号、解锁理由或本机配置写入工作流。

## macOS 签名

Mac 打包机的钥匙串须有 [signing.sha1](../apps/macos/scripts/signing.sha1) 指定的代码签名身份及私钥。脚本按指纹选择证书，先签宿主，再签主程序，挂载后再次校验。普通 Xcode 调试和单元测试不需要分发私钥。

GitHub 托管的 macOS 执行器默认没有这张证书，未预置该身份时 Mac 打包会失败。请使用已配置的 Mac 执行[本地打包](macos-development.md#构建与验证-dmg)。妥善保管加密备份，不要把私钥、证书导出文件或密码提交到仓库。切换证书可能要求用户重新授权。

使用本地签名机时，在 **Build installers** 中选择正式标签，填写同名版本并勾选 `windows_only`。该选项只在手动构建时可用，保留通用检查、Windows 测试和安装器校验，生成带 `origin.json` 的 `native-windows`。Mac 端从同一标签干净检出，运行 Swift 和 Xcode 测试，按 `.github/scripts/version.mjs` 注入相同版本，再本机打包。手动核对两端来源提交、版本、签名、文件大小和 SHA-256 后再上传四个文件，发布说明分别标明两端来源。自动汇总仍要求同一次运行的产物。

## Google 日历客户端配置

维护者在 Google Cloud 启用 Calendar API，配置同意屏幕、两项日历只读权限及测试用户。普通用户只需在系统浏览器中授权，无需申请开发者账号或导入 JSON。

| 平台 | Actions Variables（已有的客户端 ID） | Actions Secrets（配套的客户端密钥） |
| --- | --- | --- |
| macOS | `YTIV_GOOGLE_MACOS_CLIENT_ID` | `YTIV_GOOGLE_MACOS_CLIENT_SECRET` |
| Windows | `YTIV_GOOGLE_WINDOWS_CLIENT_ID` | `YTIV_GOOGLE_WINDOWS_CLIENT_SECRET` |

1. 打开 [Google Auth Platform → Clients](https://console.cloud.google.com/auth/clients)，选中 Ytiv 项目，分别打开 macOS 和 Windows 的 **Desktop app**。核对各自的 `client_id` 与表中对应的仓库变量一致。
2. 在本机查看创建时下载的 JSON，只复制 `installed.client_secret` 的值，去掉引号。若没有保存，在对应客户端的详情中点 **Add secret** 并立即保存新值。参阅 [Google 的密钥轮换说明](https://support.google.com/cloud/answer/15549257?hl=en)。
3. 前往仓库的 [Settings → Secrets and variables → Actions → Secrets](https://github.com/onekyuu/ytiv/settings/secrets/actions)，选择 **New repository secret**。按表填写名称和对应平台的值，点击 **Add secret**。轮换时更新同名 Secret。不要上传 JSON 或把密钥放进 Variables。
4. 在可信提交上重新打包。先用独立测试账号验证新包的登录和刷新，确认不再依赖旧密钥后再停用旧值。更新仓库设置不会修改已经分发的应用。

手动和标签构建将各平台的配置通过 `YTIV_GOOGLE_CLIENT_ID` 和 `YTIV_GOOGLE_CLIENT_SECRET` 传入对应的原生打包步骤。正式版本缺项、格式错误或产物与输入不符时终止。开发和 Beta 构建可同时省略两项。构建校验无法判断两个格式正确的值是否在 Google 端配对。

> [!IMPORTANT]
> [Google 桌面应用属于公共客户端](https://developers.google.com/identity/protocols/oauth2/native-app)。客户端 ID 和配套密钥会进入 Mac 应用的 Info.plist 或 Windows 桌面程序的程序集元数据，拿到安装包的人可以提取。仅使用专用桌面客户端。不要使用 Web 服务端密钥、服务账号私钥或个人令牌。不要分享原始构建日志、临时目录或构建缓存。PKCE 及用户授权仍然必需。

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

核对草稿对应的标签、提交、预发布状态、实际安装包大小和变更说明。Mac 使用固定自签名证书，未公证。Windows 精简版未签名，缺少系统依赖时使用[运行时引导](windows-installation.md)。公开前复核 [Windows 安装验收](../openspec/changes/reduce-windows-installer-size/tasks.md)、[专注提醒](../openspec/changes/add-focus-end-notifications/tasks.md)、[浏览器联调](../openspec/changes/refine-chrome-focused-tab-blocking/tasks.md)和[云端账号限制](../openspec/changes/add-cloud-calendar-sources/acceptance.md)，写清仍未覆盖的范围。确认无误后在 GitHub 手动公开。

## 失败处理

- 构建、包内版本、来源或摘要检查失败时不写 Release。先检查对应 job 的错误和跳过项，再重跑失败任务。禁止用 StageOnly 文件或单独的桌面程序充当安装器。
- 上传中断时优先在原运行中重跑失败的草稿任务。保留草稿正文中的来源标记。已有附件摘要相同会跳过，只补缺件。重建的二进制可能不同，遇到冲突请人工核实，不覆盖原附件。
- 草稿已公开、标签移动或来源不明时停止。若已发布的版本需回退，保留原标签和校验记录，按[Mac](macos-development.md)和[Windows](windows-installation.md)说明恢复兼容旧版，修复后使用新标签。
- 在具备授权的独立测试仓库回放 PR、手动构建、保护标签及失败重试。确认只有草稿任务能写入，草稿保持未公开，日志和附件不含个人数据。

在仓库根目录执行 `npm --prefix .github ci --ignore-scripts`、`npm --prefix .github test`、`npm --prefix .github run validate` 和 `actionlint .github/workflows/*.yml` 可复查本地流程。模拟发布测试不调用真实发布接口。
