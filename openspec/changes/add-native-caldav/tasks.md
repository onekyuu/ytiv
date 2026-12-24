# Tasks

按公开入口逐项先测失败，再做最小实现和回归。环境问题单独记录。仅使用合成数据、隔离配置和临时凭据库。

## 1. 原生只读客户端

- [x] 1.1 通过两端目录入口验证 HTTPS 和多级日历发现，支持直接集合、同源跳转和有效目录筛选（D01）。
- [x] 1.2 先测恶意地址、异常多状态 XML、认证和限流响应，补齐同源校验及错误处理（D02、D05）。
- [x] 1.3 通过共享合成 REPORT 验证七天窗口、折行转义、时区、重复改期、取消和去重，拒绝不完整响应（D04）。

## 2. 连接和界面

- [x] 2.1 先测 Mac 连接确认、钥匙串隔离、读取、切换、失效及断开，再接入已保存来源和刷新流程（D03–D05）。
- [x] 2.2 先测 Windows 旧来源迁移、CalDAV 凭据恢复、选择和调度，再接入 DPAPI 和原有刷新流程（D03–D05）。
- [x] 2.3 先测两端设置入口和取消，再加入服务地址、用户名、密码、复用及重新连接操作（D01、D03）。

## 3. 验收

- [x] 3.1 更新用户文档和隐私披露，复核工程文件及本机可执行的回归、严格校验。
- [ ] 3.2 Windows 实机验证界面、DPAPI、切换和断开清理。
- [ ] 3.3 使用隔离 WPS 账号在两端核对真实认证、重复日程、修改、撤权和离线恢复，不记录真实数据。

## 4. 刷新和目录缓存

- [x] 4.1 用可控时钟验证两端 CalDAV 在 60 秒刷新，Google 仍为 300 秒，保留失败退避和离线截止。
- [x] 4.2 检查连续日程查询的请求序列、目录过期、地址失效和来源隔离。
- [x] 4.3 在两端配置界面注明正常每 1 分钟刷新，更新三语 README 和相关说明，复跑回归。

## 5. macOS 钥匙串读取

- [x] 5.1 先统计已保存连接切回及轮询的读取次数，再按连接复用成功读取的凭据，复验并发读取、替换、删除及认证失败。
- [ ] 5.2 在独立测试账号上用真实旧版钥匙串项目覆盖升级，检查实际提示次数和拒绝授权后的恢复。

## 本机验证记录

使用 `fixtures/calendars/caldav.json` 的合成数据。Mac 测试类为 `CalDAVTests`，Windows 为 `CalDavTests`。下列同名用例在 Swift 中以 `test` 开头。

| 任务 | 首次失败 | 通过结果 |
| --- | --- | --- |
| 1.1 | `DiscoverAndSelectEventCollections` 返回空目录，缺少 Writing | 两端都能从入口、主体和主目录发现日历，筛选掉非事件集合 |
| 1.2 | `RejectsUnsafeDiscoveryAndClassifiesFailures` 在 405 后未正确回退至根路径。`ForbiddenSiblingDoesNotHideReadableCalendarOrTruncateReport` 遇到同级 403 时中断目录读取 | 两端允许跳过无权访问的同级集合，拒绝跨源、危险 XML 及部分失败的 REPORT |
| 1.3 | `ExpandedWindowKeepsOccurrenceAndText` 没有读到预期的三个实例 | 两端通过，改期保留身份，折行标签可匹配，拒绝未展开的系列 |
| 2.1、2.2 | `ConfirmRestoreSwitchAndRevoke` 分别遇到 `missingResource` 和 `ReconnectException`。Mac 另隔离旧偏好并显式设置初始开关 | 确认、恢复、切换、401 和断开通过。Mac 使用独立钥匙串条目，Windows 在 Mac 上使用临时内存凭据库 |
| 2.3 | `testCalDAVSetupWithoutGoogleKeepsOriginalSourceOnCancel` 找不到 davServer | Mac 新用例和 `testCloudSetupDoesNotChangeSourceOnCancel` 均通过。Windows 的 `CalendarControlsOfferCalDavAndNameSuggestions` 仅完成编译，运行归入 3.2 |
| 3.1 | `node --test .github/tests/website.test.mjs` 未在首页和隐私页找到 CalDAV | 三语页面补充后网站相关测试通过 |

### 命令与覆盖范围

- 在 `apps/macos` 运行 `xcodegen generate`。已有目录配置覆盖新增文件，工程差异仅登记两个实现文件和一个测试文件。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' test` 使用临时构建目录。开发时加 `-only-testing:YtivTests/CalDAVTests`，最终全套 130 项通过，2 项 LiveCalendarTests 因没有接入真实日历而跳过。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -only-testing:YtivUITests/ProfileWindowTests/testCalDAVSetupWithoutGoogleKeepsOriginalSourceOnCancel -only-testing:YtivUITests/ProfileWindowTests/testCloudSetupDoesNotChangeSourceOnCancel test` 通过 2 项。
- `dotnet restore apps/windows/Ytiv.slnx -p:EnableWindowsTargeting=true` 和 `dotnet build apps/windows/Ytiv.slnx --no-restore -p:EnableWindowsTargeting=true` 交叉编译通过，0 警告、0 错误。`dotnet test apps/windows/tests/Ytiv.Core.Tests --no-build` 通过 34 项，`dotnet test apps/windows/tests/Ytiv.RuntimeSetup.Tests --no-build` 通过 24 项。
- `dotnet test <临时目录>/portable --no-restore --filter "FullyQualifiedName~CalDavTests|FullyQualifiedName~CalendarMigrationTests|FullyQualifiedName~ProviderTests"` 通过 19 项。临时 net10.0 测试工程直接引用 Windows 云端代码、会话、设置、共享样例和上述测试，替换仅限 Windows 的凭据库。Windows 上需再运行 `dotnet test apps/windows/tests/Ytiv.Offline.Tests` 和 `dotnet test apps/windows/tests/Ytiv.Interactive.Tests`，验证 DPAPI 和 WPF。
- `xcrun swift test --package-path packages/FocusCore` 通过 36 项，`npm --prefix extensions/chrome test` 通过 15 项，`npm --prefix .github test` 通过 28 项。检查新增文件、`git diff --check` 和 `openspec validate --all --strict` 均通过。
- 3.3 尚无隔离 WPS 账号。需对照服务端实际目录及重复实例，确认支持 REPORT 的 expand，再验证修改、撤权、断网和恢复。未读取真实用户日程。

### 4. 分来源轮询回归

- 4.1 Mac `CalendarRefreshTests.testPollIntervalBySource` 首次在第 60 秒等不到 CalDAV 刷新，Windows `CalDavTests.PollsCalDavAfterOneMinute` 的最近成功时间仍为第 0 秒。改动后两端第 59 秒不刷新、第 60 秒刷新。Google 保留 300 秒，Windows 通过 `CloudTests.PollWakeManualAndLatePages` 和 `ThrottleOfflineAndMonotonicExpiry` 验证。
- 4.2 两端 `PollReusesOnlyValidDirectoryAndAlwaysReadsEvents` 首次第二轮仍发 PROPFIND，Mac 把 REPORT 样例当目录解析而报 incomplete。改为仅复用目录后，修正测试对七天窗口右边界的预期，时间向前推进会纳入第 4 个实例。第 60、299 秒只发 REPORT，第 300 秒重新发现，404 及切换或停用后重新读取目录。
- 4.3 配置提示文本在两端源文件中首次均缺失，更新后检查通过。Mac 使用上面的 YtivUI 命令复跑，首次自动化服务超时，重试后 2 项通过，包括刷新提示和取消。Windows `CalendarControlsOfferCalDavAndNameSuggestions` 增加切换来源时提示显示与隐藏的断言，仅完成交叉编译，实机验证保留在 3.2。
- 复跑上述 Ytiv 命令，先用 `-only-testing:YtivTests/CalendarRefreshTests -only-testing:YtivTests/CalDAVTests` 通过 19 项。直接运行无宿主的 xctest 不能提供应用包资源，最终通过 Xcode 独立重试完整宿主测试，132 项通过、2 项 LiveCalendarTests 跳过。临时 .NET 工程在上面的筛选条件中增加 `|FullyQualifiedName~CloudTests.PollWakeManualAndLatePages|FullyQualifiedName~CloudTests.ThrottleOfflineAndMonotonicExpiry`，23 项通过。Windows 方案编译无警告或错误，核心及运行时测试分别通过 34、24 项。
- 三语 README 的 63 处本地链接及锚点、两端间隔说明、`git diff --check`、新增文件和 `openspec validate --all --strict` 均检查通过。

### 5.1 macOS 凭据复用

通过内存凭据库和合成响应运行 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" test -only-testing:YtivTests/CalDAVTests`。首次分别按方法名筛选，修复后复跑。

- `testSavedSelectionAndPollsReadCredentialsOnce` 首次读取 4 次，修复后 1 次，切回及三次日程查询的响应全部消费。
- `testConcurrentReadsReplacementAndRemoval` 首次替换和删除后仍返回旧账号，修复后两次并发请求只读一次，替换及删除生效。
- `testOnlyAuthenticationRejectionForcesNewCredentialRead` 用 HTTP 408 模拟临时故障，401 后首次未重读，修复后再查询时读取一次。初版样例的 503 携带 Retry-After，触发限流，未作为有效失败。
- 追加 `CalendarCredentialTests`、`CalendarRefreshTests` 和 `ProviderTests` 后 55 项通过。去掉筛选共 146 项，143 项通过，跳过两项真实日历和一项需显式启用的撒花预览。
