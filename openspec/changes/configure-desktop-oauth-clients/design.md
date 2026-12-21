# Design

## Context

Mac 的 [Info.plist](../../../apps/macos/Ytiv/Info.plist) 已声明 Google 客户端 ID 构建变量。[Windows Accounts](../../../apps/windows/Ytiv.Desktop/Cloud/Accounts.cs) 启动时读取环境变量。正式包需在用户没有开发配置时提供同样的连接入口。

## Decisions

### 由维护者配置桌面客户端

按[发布说明](../../../docs/release.md#google-日历客户端配置)配置下表。[双平台构建](../../../.github/workflows/build.yml)仅向对应平台的打包步骤提供配套的 ID 和密钥，不将密钥写入命令行参数。标签工作流只显式传递这两个 Secret。

| 使用平台 | 仓库变量 | 仓库 Secret |
| --- | --- | --- |
| macOS | `YTIV_GOOGLE_MACOS_CLIENT_ID` | `YTIV_GOOGLE_MACOS_CLIENT_SECRET` |
| Windows | `YTIV_GOOGLE_WINDOWS_CLIENT_ID` | `YTIV_GOOGLE_WINDOWS_CLIENT_SECRET` |

Google 启用 Calendar API，分别注册桌面应用，使用临时回调 `http://127.0.0.1:<端口>/`。只请求 `calendar.calendarlist.readonly` 和 `calendar.events.readonly`。具体流程见 [Mac 配置](../../../apps/macos/README.md)与 [Windows 配置](../../../docs/windows-development.md)。

### 读取与发布

两端的原生脚本读取 `YTIV_GOOGLE_CLIENT_ID` 和 `YTIV_GOOGLE_CLIENT_SECRET`。Mac 通过 Xcode 写入应用的 Info.plist，Windows 使用桌面程序的程序集元数据。Windows 本地覆盖必须成对，禁止本机密钥与内置 ID 混用。连接入口、授权和刷新共用一组配置。密钥只随授权码交换与续期表单发送到 Google 令牌接口，浏览器授权仍使用 PKCE 和一次性 state。

正式版标签打包（含手动指定正式标签）检查标识的格式、平台映射及实际产物。测试构建可用合成值，本地开发和普通 PR 检查可缺省。校验客户端 ID 不能证明授权可用，真实账号验收单独记录。

## Risks / Trade-offs

[Google 桌面应用是公共客户端](https://developers.google.com/identity/protocols/oauth2/native-app)。安装包中的桌面密钥可被提取，不能用作服务端身份保证。仅允许分发对应平台的桌面客户端配置。禁止将真实密钥写入 Git、日志、独立附件、扩展和宿主。禁止将 Web 服务端密钥、账号授权文件、个人令牌或日程放入安装包。轮换后需要重新打包并验证。旧授权失效时提示重连，不切换来源。
