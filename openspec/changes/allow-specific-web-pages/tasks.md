# Tasks

从公开入口先验证目标行为缺失，再做最小实现并复跑。使用合成网址和隔离浏览器，记录首次失败、命令与结果。

## 1. 页面规则

- [x] 1.1 先测普通页面的路径、追踪与业务参数，再实现三端标准化，复验边界（P02）。
- [x] 1.2 先测 B 站同一视频分 P 及其他视频，再按 BV 号匹配（P03）。
- [x] 1.3 先测 YouTube 的 v、短链及重复参数，再按视频 ID 匹配（P04）。

## 2. 配置与传输

- [x] 2.1 先测两端旧配置、保存、模式切换与重复校验，再实现白名单页面编辑和展示（P01）。
- [x] 2.2 先测两端状态消息与 Chrome 验证，再仅在白名单传送页面摘要，回归旧快照、许可与黑名单（P05）。

## 3. 浏览器与交付

- [x] 3.1 先用隔离浏览器检查同站换页和手动返回，再接入页面判定，复验聚焦、许可到期与重连（P06）。
- [x] 3.2 更新使用、协议和样例说明，运行本机可执行的回归及严格校验。
- [ ] 3.3 两端桌面实机复验编辑、切换和打包扩展联动，未实测范围保持未勾选。

## 验证记录

以 `7d4aea9` 为基线，使用临时构建目录。未更改个人配置或安装目录，浏览器由本地测试页响应。初次 Swift 缓存和 .NET 测试端口受沙箱限制，以下首次失败均来自实际运行的断言。

### 1. 共享样例

依次运行 `xcrun swift test --package-path packages/FocusCore --filter testSharedAllowedPages`、`dotnet test apps/windows/tests/Ytiv.Core.Tests --filter SharedAllowedPages` 和扩展目录下的 `npm run build && node --test tests/sites.test.js`。每次增加一种规则的手写预期，确认三端失败后实现并复跑。

- 1.1　`testSharedAllowedPages`、`SharedAllowedPages` 和 `shared page rules normalize pasted and visited addresses` 最初对普通网页返回空值。补齐校验、端口、路径、片段和追踪参数处理后通过。
- 1.2　同组测试最初保留 BV 链接的 p 和 t，移动端与桌面端结果不同。限定标准主机和视频路径后通过。
- 1.3　同组测试最初保留 YouTube 播放参数，短链与标准地址不等价。按唯一的 v 或短链 ID 转换后通过。三端最终均通过 [31 组样例](../../../fixtures/allowed-pages.json)。

### 2. 桌面与协议

- 2.1　`testAllowedPagesSurviveReloadWithoutGrantingWholeHost`、`PageRulesAreCanonicalAndDoNotGrantTheHost` 最初接受重复或非标准条目，`testPageFieldOnlyEditsAllowList` 最初未识别重复的视频。加入保存校验、编辑和回显后通过。运行 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -only-testing:YtivUITests/ProfileWindowTests/testAllowListPageEditor test`，真实编辑器输入、保存、重开 1 项通过。已添加 Windows 的 `PagesOnlyEditableInWebsiteAllowList`，待实机运行。
- 2.2　`testOnlyAllowSnapshotSendsPageHashes` 和 `OnlyAllowSnapshotSendsPageHashes` 最初都缺少 `pageHashes`。`node --test tests/protocol.test.js` 的 `page hashes are optional and exclusive to allow snapshots` 先后复现非法摘要及 clear 误被接受。补齐白名单摘要及验证后，两端与扩展均通过。

### 3. 回归与未验证项

- 3.1　在扩展目录运行 `npm test` 和 `node --test tests/chrome.integration.js`。`allow pages restrict other videos and preserve domain and grant rules` 首次误拦目标 BV，`page allowlist rechecks same-tab navigation and manual return` 首次等不到已放行页面。接入摘要比对后单元测试 15 项、隔离 Chrome 11 项通过。另用 `YTIV_TEST_PORT=1 node --test --test-name-pattern="page allowlist" tests/chrome.integration.js` 复验合成端口，1 项通过。
- 3.2　`xcrun swift test --package-path packages/FocusCore` 36 项通过。`xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' test` 125 项通过，跳过 2 项真实日历用例。`dotnet build apps/windows/Ytiv.slnx -p:EnableWindowsTargeting=true` 交叉编译零错误、零警告。`dotnet test apps/windows/tests/Ytiv.Core.Tests` 34 项通过。扩展 `node_modules/.bin/tsc --noEmit`、`npm --prefix .github test` 28 项、`git diff --check` 和 `openspec validate --all --strict` 通过。
- 3.3　以 `YTIV_UI_TEST_DIRECTORY` 和合成日程运行 Mac Debug 应用、原生宿主和内嵌扩展。空域名列表下，首页被拦截，同 BV 带追踪和分 P 参数可访问，同标签切换另一个 BV 被拦截。核对同步消息无原网址。
- Windows 补充验证在 Mac 上用临时 net10.0 项目链接正式会话、配置、浏览器协议和测试源码，`dotnet test` 运行 10 项，含保存重启及页面快照的 8 项通过。另两项在基线和本次改动均因平台差异失败，`FailedReplacementPreservesOriginalAndCleansTempFile` 收到不同文件异常，`RecoveryRequiresExplicitChoiceAndArchivesOriginal` 缺少 Windows 时钟 DLL。未在 Windows 运行 WPF 交互、原生管道及打包联调。未访问真实视频网站。
