# Design

## Context

Mac 的 [Info.plist](../../../apps/macos/Ytiv/Info.plist) 已声明 Google 客户端 ID 构建变量。[Windows Accounts](../../../apps/windows/Ytiv.Desktop/Cloud/Accounts.cs) 启动时读取环境变量。正式包需在用户没有开发配置时提供同样的连接入口。

## Decisions

### 由维护者配置公开标识

在 GitHub Actions 仓库变量中配置以下映射。[双平台构建](../../../.github/workflows/build.yml)按作业传入原生脚本，禁止将变量拼入可执行命令文本。

| 仓库变量 | 使用平台 | 构建输入 |
| --- | --- | --- |
| `YTIV_GOOGLE_MACOS_CLIENT_ID` | macOS | `YTIV_GOOGLE_CLIENT_ID` |
| `YTIV_GOOGLE_WINDOWS_CLIENT_ID` | Windows | `YTIV_GOOGLE_CLIENT_ID` |

Google 启用 Calendar API，分别注册桌面应用，使用临时回调 `http://127.0.0.1:<端口>/`。只请求 `calendar.calendarlist.readonly` 和 `calendar.events.readonly`。具体流程见 [Mac 配置](../../../apps/macos/README.md)与 [Windows 配置](../../../docs/windows-development.md)。

### 读取与发布

Mac 沿用 Xcode 构建设置和应用包内的 Google ID 键。Windows 构建时写入桌面程序，优先使用非空本地环境变量，再取内置 ID。连接入口、授权和刷新使用同一组有效配置。Windows 原有 Google 密钥仅限配套的本地覆盖，禁止与内置 ID 混用。

正式版标签打包（含手动指定正式标签）检查标识的格式、平台映射及实际产物。测试构建可用合成值，本地开发和普通 PR 检查可缺省。校验客户端 ID 不能证明授权可用，真实账号验收单独记录。

## Risks / Trade-offs

Google 测试用户限制、刷新失败及账号访问策略可能影响登录。若更换客户端后旧授权失效，按原流程提示重连，保留其他来源。禁止将账号授权文件、客户端密钥、令牌或日程写入仓库、构建产物和日志。
