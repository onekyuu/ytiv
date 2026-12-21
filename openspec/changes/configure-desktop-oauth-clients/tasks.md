# Tasks

按[规格](specs/desktop-oauth-clients/spec.md)逐个行为从公开入口先测失败，再最小实现，复跑原用例和相关回归。记录测试名、命令、首次失败原因和通过结果。沿用已通过的行为作回归基线。工具配置、文档和实机验收按检查项记录，缺账号、设备或权限时保留对应项未勾选。

## 1. 注册与配置

- [x] 1.1 在 Google Cloud 启用 Calendar API，配置同意屏幕、只读范围和测试用户，分别注册 macOS、Windows 桌面客户端，按[设计](design.md)设置并核对两项仓库变量。

## 2. 客户端与打包

- [x] 2.1 用合成 ID 先测 Mac 打包脚本生成的应用可读取预期的 Google ID，再传入 Xcode 构建设置。复验缺少 ID 和取消授权（O01、O03）。
- [x] 2.2 清空环境变量，先测 Windows 发布物中 Google 连接可用且授权请求携带 Windows ID，再接入构建默认值。复验 ID 缺失（O01、O03）。
- [x] 2.3 先测 Windows 本地覆盖、空白覆盖及孤立密钥下的授权与刷新请求，再统一有效配置的读取，确认本地密钥不会发给内置客户端（O02）。
- [x] 2.4 用两项不同的合成值先测手动与标签构建的平台映射，再接入 Actions 变量。复验普通 PR 无需开发者账号或真实凭据（O01）。
- [ ] 2.5 先测缺值、格式错误、互换平台或产物不符时正式包不能交付，再补构建前检查和产物核验。复查日志、两个安装包和草稿附件的凭据隔离（O04）。

## 3. 联合验收

- [ ] 3.1 在隔离的 macOS 账号用正式配置逐项核对 Google 日历的首次授权、日历选择、重启续期、取消及撤权，确认原日程未改动（O01、O05）。
- [ ] 3.2 在无开发环境变量的 Windows 用户下复验 Google 日历的授权、刷新和撤权，记录账号授权限制（O01、O05）。
- [x] 3.3 更新两端开发、安装及发布说明，区分维护者注册、开发覆盖和用户登录。核对脱敏记录，不以打包成功代替真实授权验收。

## 配置记录

- 1.1　维护者确认已启用 Calendar API 并配置同意屏幕、只读范围和测试用户。已在 `onekyuu/ytiv` 设置并回读 `YTIV_GOOGLE_MACOS_CLIENT_ID` 与 `YTIV_GOOGLE_WINDOWS_CLIENT_ID`，与提供的两个 ID 分别一致。
- 2.1　`bash apps/macos/scripts/package.sh` 使用合成 ID 验证。原 Xcode 环境可继承该值，但将预期值换成另一平台的 ID 时 `verify-dmg.sh` 仍通过。显式传入构建设置并核验后，正确值通过，错误值拒绝。本机 Xcode 27.3 的 `lipo -verify_arch` 调用失败，改为读取 `-archs` 并逐项检查两种架构。
- 2.2–2.3　`dotnet publish Ytiv.Desktop -r win-x64 -c Release --self-contained false -p:PublishSingleFile=true` 增加合成 `YtivGoogleClientId` 后，首次单文件仍缺少该值。添加程序集元数据后通过。临时 net10.0 测试项目直接编译 Accounts、GoogleAuth、Models 和 GoogleClientTests。首次刷新请求在缺省与空白覆盖下都携带空 ID。修复后 `dotnet test portable` 分别在有、无内置值时运行 `LoginAndRefreshUseOnlyTheMatchingClient`，各 3 项通过。测试使用本机回环回调和模拟换码，检查了浏览器参数、登录、续期和孤立密钥。
- 2.4–2.5　`npm --prefix .github test` 中平台绑定测试首次取得空值，补齐工作流后通过。原 `verify-payload.ps1` 接受错误平台的 ID，补齐校验后拒绝。正常、缺值、非法输入、错误平台和模拟草稿等共 23 项通过。两个原生脚本在正式版本缺值和非法输入时均在构建前终止，错误未回显输入。actionlint 1.7.9 通过。
- 本地临时副本使用仓库变量运行 Mac 打包脚本和 `pwsh -File apps/windows/installer/build.ps1 -StageOnly`。挂载 DMG 与核对 Windows 发布目录后，ID 分别只出现在应用 Info.plist 和桌面 EXE。Chrome 扩展、宿主及运行时引导均未混入 ID。Windows 全解决方案交叉编译零错误、零警告，规则测试 32 项、运行时引导测试 24 项通过。
- Mac 在合成 ID 下运行 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' test`，122 项通过，2 项真实日历测试跳过。隔离的 YtivUI 用例 `testBundledGoogleClientEnablesConsentWithoutChangingSource` 和 `testCloudSetupDoesNotChangeSourceOnCancel` 分别在合成 ID 和缺少 ID 两种构建下通过。未对真实账号执行授权、撤权或读取日历。
- 2.5 的本地检查覆盖了 DMG 和 Windows 安装器输入目录。尚未在 Windows 上核对完整安装器及实际草稿附件，保留未勾选。
