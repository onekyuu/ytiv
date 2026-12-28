# Tasks

## 1. 菜单栏与日程

- [x] 1.1 从菜单栏状态项验证跨秒宽度变化，固定数字宽度并复验点击打开及辅助功能文本（F01）。
- [x] 1.2 以同一模式同时配置日历和标签，回放两端独立命中及不命中样例，核对现有优先级（F02）。
- [x] 1.3 从 Mac 模式编辑器检验仅可勾选日历，移除手输入口和合并逻辑，复验无权限、空列表、旧配置和含逗号名称（F03）。
- [x] 1.4 检查 Windows 编辑器 XAML 入口，移除手填日历和合并逻辑，更新空列表提示及桌面交互用例，交叉编译（F03）。
- [ ] 1.5 在 Windows 交互桌面运行 `EditCopyDoesNotRewriteOriginal`、`PickCalendarsByWholeName`、`NoCalendarSourceStillAllowsTags`、`BatchInputRejectsDuplicates`，核对保存、取消和标签输入。

## 2. 可见窗口拦截

- [x] 2.1 在两块屏幕上用测试文稿模拟隐藏被拒，验证全屏和最大化内容仍可见，再仅遮挡受限窗口，复验关闭提示和再次激活（F04）。
- [x] 2.2 验证临时放行和关闭目标时撤销遮挡，核对原文稿和正常隐藏路径（F05）。
- [x] 2.3 先在测试文稿已打开时从 Ytiv 启动手动专注，验证不重新激活也会隐藏，再检查多个后台应用、系统例外和放行到期（F06）。
- [x] 2.4 先对普通窗口模拟拒绝隐藏，再复用窗口遮挡，复查隐藏或同尺寸面板的实际层级、收起提示、再次激活和退出（F04–F06）。

## 验证记录

- 1.1　`testBackgroundScheduleAndReopen` 首次实测宽度由 70 变成 69 点。改用等宽数字并保留专注期间的最大宽度后，连续四次刷新宽度相同，菜单栏重新打开窗口通过。
- 1.2　`swift test --package-path packages/FocusCore` 通过 34 项，`dotnet test apps/windows/tests/Ytiv.Core.Tests` 通过 32 项。`testSharedTimelineDecisions` 和 `SharedTimelineDecisions` 均通过新增的 `calendar-or-tag` 四个检查点。两端已有规则符合要求，保留实现。
- 1.3　`testPickExistingCalendarsAndEditSelection` 首次检测到 `calendarNames`。修改后与 `testCalendarPickerWithoutPermissionStillAllowsTags`、`testCalendarPickerExplainsEmptyList`、`testEditorShowsRulesAndWarning` 和 1.1 合计 5 项通过。
- 1.4　用 Python `xml.etree.ElementTree` 检查 `ProfileEditor.xaml` 的命名控件，首次仍有 `Calendars` 文本框，修改后仅保留 `PickCalendars`、`ChosenCalendars` 和 `Tags` 三项触发控件。`dotnet build -p:EnableWindowsTargeting=true` 分别构建 Windows 交互和离线测试项目通过，均无警告。Mac 无法运行 WPF 窗口测试。
- 2.1　`testFullScreenWindowOnOtherDisplayIsCovered` 与 `testMaximizedWindowOnOtherDisplayIsCovered` 首次均在 Ytiv 获得焦点后发现测试文稿仍排在最前。按窗口编号遮挡后两项通过。再次激活全屏窗口曾使其排到遮挡前，加入层级复查后验证通过。
- 2.2　全屏用例中首次真实长按约 5 秒时收到松开事件，按规则取消。隔离测试改用 20 倍单调时钟，无需改动 30 秒放行规则。放行后遮挡已撤，系统拒绝协作激活，补一次普通激活后原进程重新获得焦点，测试文稿内容保留。最大化用例验证关闭目标后遮挡消失。`testFocusStartsOverAnUnsavedDocument` 验证正常隐藏与取消放行。未使用真实微信或个人日程。
- 界面测试在临时副本中用独立标识、合成日程和测试应用执行。`xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -only-testing:YtivUITests/<测试类>/<方法> test`。测试类分别为 `ProfileWindowTests` 和 `AppInterceptionTests`。
- 最终合跑上述 8 项界面测试全部通过。`xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' test` 在单元测试副本执行 136 项，134 项通过，2 项因未指定专用测试日历跳过。未实测微信或 Windows 桌面。

### 2.3–2.4 普通后台窗口回归

基于 v0.8.1。界面测试只操作 YtivTestPad 和隔离的 Ytiv 副本，副本中仅将客户端标识改为 `local.ytiv.diagnostic` 并重新生成工程。使用两台显示器，普通窗口场景不依赖副屏。命令为 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath build test -only-testing:YtivUITests/AppInterceptionTests/<方法名>`。

- 2.3　`testManualHidesAlreadyOpenWindow` 首次确认手动专注生效后，原文稿仍未隐藏。改为限制变化时按进程检查所有在屏幕上有窗口的常规应用，复跑通过。启动时直接断言隐藏，重新激活后验证失去焦点且确实隐藏或被同尺寸面板遮挡，不能只凭焦点切换通过。
- 2.4　`testManualCoversOrdinaryWindowWhenHideIsRefused` 首次未找到遮挡文稿的面板。取消多屏和最大化限制后，普通窗口与 `testMaximizedWindowOnOtherDisplayIsCovered`、`testFullScreenWindowOnOtherDisplayIsCovered`、`testFocusStartsOverAnUnsavedDocument` 和 2.3 的手动启动用例共 5 项通过。另测 `testDirectGrantReturnsToDraftAndExpiresWithoutSwitch`，长按放行、原文稿保留及许可到期重新隐藏通过。
- 在仓库运行 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" build-for-testing`，再改为 `test-without-building`。包括 `testManualChecksVisibleAppsWithoutTakingFocusAndRechecksExpiredGrant` 在内共 144 项通过，跳过 2 项真实日历测试和 1 项需显式开启的撒花预览。
- `testManualPreservesDraftAndEndsAfterConfirmation` 两次在输入英文理由后未进入确认页。改用其他界面测试使用的数字样例并先断言提交按钮可用，保留完整 60 秒等待和文稿检查，单独复跑通过。未改变产品的提前结束逻辑。
- `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$RELEASE" ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' CODE_SIGNING_ALLOWED=NO build` 通过，`lipo -archs` 确认两种架构。未安装、未发布。未在仅接一块显示器的机器上或真实微信中验证。
