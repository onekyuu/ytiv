# Tasks

按项先用公开入口和合成数据验证期望行为缺失，再做最小实现和回归。记录测试名、命令、首次失败原因及通过结果。浏览器联调用独立配置，缺少设备或权限时保留相应验收项。

## 1. 浏览器身份与通信

- [ ] 1.1 在隔离的 Edge 稳定版中核对加载路径、扩展 ID、平台识别、Native Messaging 参数、当前用户目录和 Windows 注册回退。记录两端可复现步骤及未覆盖项（E01、E04）。
- [x] 1.2 在共享协议样例和 TypeScript 测试中先测 Chrome、Edge 探测及长连接目标、未知端和旧消息，再统一宿主选择与浏览器标识，保持现有 ID 和最小权限（E03–E04）。
- [x] 1.3 两端先测合法请求、错误来源、超限、旧版 Chrome 和停用后的 Edge 请求，再接入宿主及桌面端分流。验证未授权请求不能读取规则或触发放行（E04、E07）。

## 2. 桌面集成

- [x] 2.1 在 Mac 临时支持目录先测 Edge 独立注册、路径变更、升级、冲突和移除，再扩展安装记录及修复逻辑（E01–E02）。
- [x] 2.2 在 Windows 隔离注册表替身先测两个浏览器的启用、视图、回退、移除及共享文件保护，再实现注册和安装器清理（E01–E02、E04）。
- [x] 2.3 用可控时钟先测两端独立心跳、仅探测、私密窗口授权、5 秒与超过 10 秒断线、交换角色、重连和到期，再接入各浏览器进程识别及软拦截（E03、E05、E08–E09）。
- [ ] 2.4 先测 SwiftUI 与 WPF 的浏览器选择、复制路径、安装提示、连接状态、修复和移除，再更新设置与引导。核对每个配置和 InPrivate 的覆盖说明（E01–E05）。

## 3. 网站执行和验收

- [x] 3.1 在隔离浏览器先测聚焦切换、黑白名单、指定视频、临时放行、手动返回与离线截止，复用现有执行逻辑并回归 Chrome。若已接入手动专注，加测日历接管时两端同步切换（E06–E09）。
- [x] 3.2 更新 PRD、三语 README、扩展说明、安装与隐私披露。检查两端打包内容、同一扩展 ID、共享样例和 OpenSpec 严格校验。
- [x] 3.3 macOS 实机用独立配置验证 Edge 单独运行、与 Chrome 并行、InPrivate、重连、安装升级和移除。
- [ ] 3.4 Windows 实机独立验证相同场景，补测 Edge 注册缺失时的回退和移除一端后另一端仍能工作。

## 本机验证记录

- 1.1–1.3　用微软签名且校验通过的 Edge 159.0.4402.72 稳定版在 Mac 临时目录加载同一 MV3 包。核对扩展 ID、浏览器标识、独立宿主名和原生往返。未安装到系统或读取日常配置。Windows 真实注册回退仍待实机验证。
- `npm --prefix extensions/chrome test` 最初发现 Edge 探测缺少浏览器标识，register.test.js 第二次注册错误占用 Chrome 路径。修复后 17 项通过，`node_modules/.bin/tsc --noEmit` 通过。Chrome 保留 v1 报文，Edge 的 ping、sync、unlock 使用同一浏览器标识，未知标识和停用后的请求被拒绝。
- 2.1–2.3　Mac 与 Windows 的 SeparateEdgeRegistrationAndSharedFiles 最初将 Edge 视为已启用，BrowserConnectionsAreIndependent 最初出现 Mac 混记心跳和 Windows 拒绝 Edge 同步。修复后，单独启用、修复、移除、保留共享文件、5 秒与 11 秒断线以及交换角色均通过。ModifiedEdgeManifestDoesNotReactivateAfterRemoval 首次发现冲突文件残留会重新启用集成，改为单独记录启用状态后通过。命令及 Windows 临时测试工程范围见[手动专注记录](../add-manual-focus/tasks.md)。
- 2.4　YtivUI 的 testFirstLaunchOffersBrowserSetupAndRemembersRemoval 最初找不到 Edge 入口。补齐引导后，实测选择 Edge、启用、重启、移除与恢复 Chrome 通过。WPF 的 ConnectionDialogsReturnToSettings 已补充 Edge 与 InPrivate 引导断言，只完成交叉编译。
- 3.1、3.3　在 `extensions/chrome` 执行 `node --test tests/chrome.integration.js`，设置 CHROME_FOR_TESTING 指向 Chrome for Testing。切换为 Edge 可执行文件并设置 YTIV_TEST_EDGE=1 再运行。两个浏览器各 11 项通过。InPrivate 首次因扩展管理页控件差异超时，改用 Edge 独立配置的权限开关，实际授权后拦截成功。
- 指定 CHROME_FOR_TESTING 和 YTIV_EDGE_EXE 后运行 `bash scripts/test-mac.sh dual`，真实调试宿主与隔离 Ytiv 客户端同时连接两款浏览器。手动专注时两端均拦截合成页面，退出 Edge 超过 10 秒后仅 Edge 显示断开。跨日历接管的两端快照使用可控时钟另测。升级、冲突及移除使用隔离安装目录。
- 3.2　`node --test .github/tests/website.test.mjs` 最初报告首页与隐私页缺少 Edge。更新三语文档及披露后 `npm --prefix .github test` 28 项通过。Mac 用 `xcodegen generate` 更新已有源码目录下的界面文件引用，Release 通用构建通过 `apps/macos/scripts/verify-release.sh`，包内扩展逐文件一致。Windows 按安装脚本参数 `dotnet publish -r win-x64 -c Release --self-contained false -p:PublishSingleFile=true -p:EnableWindowsTargeting=true` 核对桌面端与宿主均为 x64，检查扩展资源清单。未生成正式安装器。
- 3.4　待 Windows 11 实机验证注册表回退、安装器升级与卸载、双浏览器并行、桌面交互及 InPrivate。测试应使用专用用户，浏览器配置目录不能隔离真实注册表。
