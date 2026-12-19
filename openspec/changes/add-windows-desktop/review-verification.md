# 第 1–4 组 Praxis 审查修复

基线为 3682497。按原审查编号记录，不改变后续组或真实账号验收。除单独标明外，红灯在 apps/windows 运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter 方法名 --logger "console;verbosity=normal"`，绿灯移除过滤条件，使用隔离目录、假时钟和合成响应。

## 1. 离线实例退出后不复活 · 已通过

OfflineEndedInstanceStaysClosedAfterClockRewind 使用 google.json，将结束设在第 7 分钟。第 5 分钟限流，结束后回拨一分钟，首次发现旧实例重新生效。离线延续退出时清空旧事件，收到新结果后才重新匹配。离线 48/48。

## 2. 凭据清理可恢复 · 已通过

LockedCredentialCleanupSurvivesRestart 两个分支首次均在旧凭据被占用时抛 IOException，分别覆盖主动断开和授权替换。RetryCleanupWithoutActiveSource 首次无清理提示，使用 `YTIV_INTERACTIVE_TESTS=1` 与 `dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter RetryCleanupWithoutActiveSource` 验证。旧 ID 随配置更新记录，重启或按钮可幂等重试，不影响其他连接。离线 50/50，交互全量 23/23。

## 3. 相同选择保留调度会话 · 已通过

ReconfirmingSameCalendarKeepsGrantAndSkip 首次重读并确认同一目录后原许可丢失。按来源、连接、数据库、字段映射及资源 ID 集区分选择，重读不重建同一调度器。复验提前结束后重读不复活，改为同名不同 ID 后按新资源重算。离线 51/51。

## 4. 唤醒与轮询去重 · 已通过

SystemRefreshAtPollDeadlineReadsOnceAfterLocalExpiry 在第 11 分钟触发唤醒、解锁、时区改变或改时。首次请求时观察到仍在专注，随后又请求一次。把本地过期和调度放在网络请求前，系统事件仅走一次显式刷新。四种输入现在均只观察到一次空闲状态，紧随其后的 Tick 不重复请求。离线 55/55。

## 5. 正文可见性 · 已通过

OnlyVisibleHtmlCanTriggerFocus 使用 google.json、outlook.json 派生正文。首次两端均把 display:none 和 visibility:hidden 的标签拼入备注。过滤内联隐藏样式后只保留可见标签，规则库不再误触发。离线 57/57。只检查本地 DOM 及常见内联声明，不加载外部 CSS 或执行脚本。

## 6. 标签校验与分词 · 已通过

- 新增共享 tag-rules.json 的 11 组独立预期。在 apps/windows 运行 `dotnet test tests/Ytiv.Core.Tests --no-restore --filter SharedTagValidationAndMatching`，在仓库根目录运行 `swift test --package-path packages/FocusCore --filter testSharedTagValidationAndMatching`。首次两端均接受含分隔标点的标签，Swift 调度还匹配了多个 # 的非法标签。两端复用各自的分词边界后，.NET 规则 32/32，Swift 33/33。
- LegacyTagCanBeEditedWithoutLosingOtherSettings 及 Swift testLegacyTagCanBeEditedWithoutLosingOtherSettings 首次发现旧配置被判损坏。原样读取及保留旧标签时使用原格式约束，新增或编辑标签时严格校验。离线 58/58，Swift 34/34。
- Swift 基线和回归均在 WSL Ubuntu 24.04 使用验签后的临时 Swift 6.0.3，指定 `--scratch-path "$work/build" -Xswiftc -sdk -Xswiftc "$work/sysroot"`，另为 Clang 指定同一 sysroot。临时工具链有 SDKSettings.json 与 libc 探测警告，已确认 XCTest 实际执行。未在原生 macOS 验证。

## 修复后的调用路径复查

- 第 2 项补测 RestoringBackupResumesCleanup。启动时配置损坏，恢复带待清理 ID 的备份，首次发现旧凭据仍可读。恢复后从已恢复的配置重试清理。
- 第 3、4 项补测 ReconfirmAtPollDeadlineReadsOnce 和 RejectMalformedReselectionBeforeComparingResources。首次在轮询到期时确认同一选择，共观察到 3 次读取，预期含启动共 2 次。无效资源触发 NullReferenceException。分开配置保存时的本地重算与来源变化后的轮询，先验证选择再比较。上述三项按文首命令用 `--filter "RestoringBackupResumesCleanup|ReconfirmAtPollDeadlineReadsOnce|RejectMalformedReselection"` 验证，离线回归 61/61。
- 第 6 项补测 LegacyTagPreservesWebsiteRelease。设置 `YTIV_INTERACTIVE_TESTS=1` 后运行 `dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter LegacyTagPreservesWebsiteRelease`。首次发现旧标签导致合法主机名也无法打开临时放行窗口。仅按域名规则检查目标后，带协议的输入仍被拒绝，合法目标可打开窗口，1/1 通过。

## 最终回归

- 在 apps/windows 运行 `dotnet restore`、`dotnet build --no-restore`，0 个警告，0 个错误。运行 `dotnet test --no-build`，规则 32/32、离线 61/61，交互默认跳过 24 项。设置 `YTIV_INTERACTIVE_TESTS=1` 后运行 `dotnet test tests/Ytiv.Interactive.Tests --no-build`，24/24。Swift XCTest 最终复跑 34/34。
- 复查 3682497 之后的工作区差异和新增文件。云端的连接管理负责凭据重试，桌面会话负责过期和调度顺序。沿主窗口请求入口核对域名验证，沿两端配置读写与调度入口核对标签边界。新增共享数据由两端规则测试读取，云端测试复用原有合成响应和时钟。未接入真实账号，保留原有验收任务。
