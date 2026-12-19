# 第 6 组验证记录

Windows 用 Node 24.24.0 与 .NET 10.0.405。除另有说明，先在 `apps/windows` 运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter 方法名 --logger "console;verbosity=normal"`，再去掉过滤条件跑全套。浏览器测试使用合成消息和隔离端点，不改开发账号的 Chrome 注册。

## 6.1 · 待验收

原构建在 Windows 报 cp 不存在。改用 Node 文件复制，默认测试只调用 JS，Bash、DMG 与 Xcode 检查保留独立脚本。仓库根目录运行 `npm.cmd --prefix extensions/chrome ci --no-audit --no-fund` 和 `npm.cmd --prefix extensions/chrome test`，通过 7 项，产物清单密钥导出 ID 为 kkjebfhpdhgdkgkfkbekpjmmgdfheonn。无 Mac 环境，保留双平台验收。

## 6.2 · 通过

`npm.cmd --prefix extensions/chrome test` 的 probe and live sync 首次在 win、linux 误连 Mac。统一通过 getPlatformInfo 选择宿主，模拟三平台，探测后仍待同步，收到 clear 后才显示已同步。10/10。

## 6.3 · 通过

BinaryHostChecksOriginAndFrameLimits 首次合法来源及 parent-window=0 也被拒绝。二进制回放验证来源、截断、无效 JSON、负数及请求和回复上限。离线 69/69。进程转发在 6.4 接入。

## 6.4 · 通过

LocalSessionSupportsTwoClients 首次两个客户端均无响应。使用随机管道真实并发读写，双端限定当前用户并核验会话，服务端排除网络登录。跨用户、会话、远程的判定用合成身份，未在另一台主机发起连接。离线 70/70。

## 6.5 · 通过

SnapshotUsesSharedProtocolAndSafeDeadline 首次探测返回空。复用 chrome-protocol.json 逐字段比较 state 与 clear，拒绝不合法请求。探测不更新时间，重复同步不推进修订，取调度边界与云端有效期的较早者，重启生成新实例。离线 71/71。

## 6.6 · 通过

UnlockOnlyOpensPromptForCurrentExactHost 首次合法 unlock 无响应。对共享 unlock 验证只打开解除入口，30 秒后仅 www.youtube.com 有许可，过期、旧修订或无效主机不接受。离线 72/72。

## 6.7 · 通过

FallbackOnlyAfterTenSecondsOfMissingSync 首次超过十秒不限制。按已识别的安装路径、运行实例和名单判定，5 秒及恰好 10 秒保持可用，超过后仅限制该 Chrome，同步即恢复，无痕授权不单独降级。离线 73/73。Chrome 页可排查加载状态，注册修复按钮随 7.3 接入。

## 6.8 · 待验收

缺少一次性 Windows 账号，未写当前用户的注册表，未启动个人 Chrome。FullRelayReturnsCurrentSnapshotAndRejectsStaleUnlock 在隔离管道串联二进制帧、桌面端与共享协议，1/1。尚需核对真实视频卸载、新访问、允许页面、到期手动返回及注册清理。

## 6.9 · 通过

核对平台选择、本机协议 v1、每个配置和无痕边界。共享样例精确比较快照，实际传送规则、名称、截止与主机许可，不含日程内容、理由和完整网址。检查扩展 README、worker.ts 和 ChromeSession.swift，Mac 实机保留给 6.1 与 8.4。
