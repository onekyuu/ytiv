# macOS 客户端

这里包含 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

应用级的 `AppRuntime` 持有模式库、调度器和菜单栏入口，窗口关闭不会停止调度。启用日历联动后，`CalendarInput` 只向当前选定的 `CalendarFeed` 或 `CloudCalendarFeed` 请求未来七天内及当前仍在进行的事件，转换为 [FocusCore](../../packages/FocusCore/README.md) 的输入。重复日程用条目标识和原定发生时间区分实例。

`FocusMonitor` 以实际时间计算剩余秒数，按下一次状态变化、日历通知和唤醒事件重算，并定期刷新查询窗口。权限丢失时清空当前会话和规则快照，旧请求的结果不会覆盖新状态。日历只读检查与自动联动分开控制。

在「设置与连接 → 专注提醒」可关闭「专注完成时撒花」或点击「预览撒花」。日历或手动专注自然完成并进入空闲后，鼠标所在屏幕会飘落短彩片。连续专注、提前结束和延迟超过五秒的提醒不撒花。开启系统「减少动态效果」后暂停播放。动画使用随包的 [canvas-confetti 1.9.4](Confetti/confetti.browser.js)（[ISC 许可](Confetti/LICENSE)），[Realistic Look](Confetti/realistic.html) 可直接在本地浏览器打开预览。

客户端通过本地消息端口响应 [Chrome 扩展](../../extensions/chrome/README.md)的连接检查和同步。`ChromeSession` 在主线程读取专注快照，验证网站放行请求并打开已有的长按界面。`FocusMonitor` 负责同步超时与临时许可，`ApplicationGuard` 按当前判定切离 Chrome 或 Edge。协议及运行步骤见[扩展说明](../../extensions/chrome/README.md)。登录启动使用系统的 `SMAppService.mainApp`，测试用隔离的注册状态替代真实登录项。

临时放行和提前结束共用调度器中的单次专注状态。日历起止使用系统时间，长按、等待与放行到期使用单调时钟。提前结束只从本地调度输入中排除当前实例，其他重叠日程立即重新参与匹配。许可和跳过记录仅保留在内存中。

`ApplicationGuard` 在专注实例、模式或许可变化时检查前台应用和屏幕上有窗口的后台应用。前台激活时单独复核当前应用。两条路径使用相同的名单与系统例外。受限应用先尝试隐藏，`WindowCover` 按窗口编号遮挡仍可见的普通、最大化和全屏窗口。只有前台拦截才切回当前状态页。收起提示不放行，专注结束不自动打开已隐藏的应用。

界面测试使用独立的 `YtivTestPad` 目标验证隐藏、未保存内容保留和许可到期。此目标仅供 `YtivUI` 测试使用。测试中包含真实长按及等待，运行时请勿切换前台窗口。

发行版将宿主和编译后的扩展放入应用包。首次从系统或用户的 Applications 目录启动后，`ChromeInstallation` 管理当前用户的宿主注册、扩展目录和安装记录。设置页区分本机安装与实际连接。Debug 客户端仅在指定隔离测试目录的安装测试中启用自动安装，普通调试不改动日常浏览器配置。构建前请先编译扩展，详见[打包命令](../../docs/macos-development.md#构建与验证-dmg)。

## 云端日历开发配置

在「设置与连接 → 选择日历来源」中选择 Apple 日历、Google Calendar 或 CalDAV。正式构建由[发布流程](../../docs/release.md)注入 macOS 对应的 Google 桌面客户端 ID。默认测试使用[合成数据](../../fixtures/calendars/)，无需安装日历客户端或准备个人账号。

- **Google**　在 Google Cloud 测试项目启用 Calendar API，设置 OAuth 同意屏幕。外部应用处于测试状态时将专用测试账号加入测试用户。按[桌面应用授权文档](https://developers.google.com/identity/protocols/oauth2/native-app)创建「桌面应用」客户端。回调为 `http://127.0.0.1:<临时端口>/`。仅请求 `https://www.googleapis.com/auth/calendar.calendarlist.readonly` 和 `https://www.googleapis.com/auth/calendar.events.readonly`，用于选择日历及读取标题和备注。
- 授权由系统浏览器发起，使用一次性 state 和 PKCE S256，换码时复用同一次请求的完整回调 URL。客户端 ID 为公开标识。不要把客户端密钥、令牌或含密钥的下载文件加入工程。

正式打包要求同时提供 Google 桌面客户端 ID 和配套密钥，见[维护者配置步骤](../../docs/release.md#google-日历客户端配置)。本地开发时先在受保护的构建环境里设置 `YTIV_GOOGLE_CLIENT_SECRET`，再将示例 ID 换成同一个桌面客户端的 ID。不要在命令行参数或工程文件中填写真实密钥。两项均可省略，此时 Google 新连接不可用，Apple 日历不受影响。

```sh
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -configuration Debug \
  -derivedDataPath apps/macos/build \
  YTIV_GOOGLE_CLIENT_ID=10001-macosdemo.apps.googleusercontent.com build
```

构建后用 `plutil -extract YtivGoogleClientID raw apps/macos/build/Build/Products/Debug/Ytiv.app/Contents/Info.plist` 核对 Google ID。普通配置 `calendar-source.json` 保存联动开关、当前来源及各连接的资源选择。令牌仅写入系统钥匙串。切换保留已有授权，主动断开仅移除指定连接。自动化测试使用独立随机服务名和合成令牌，回调测试只访问本机临时端口。

## 选择和验证云端日历

1. 在「设置与连接 → 选择日历来源」中选择平台。新连接完成授权后勾选要读取的日历，点「确认使用」。切换保留当前自动专注开关，首次使用需要手动开启。切换前取消不会替换正在使用的来源。
2. 在模式编辑器按日历名或标题、备注中的完整标签匹配。若多个日历重名，连接时可按 ID 区分，模式名称仍匹配该账号中所有同名的已选日历。先在网页端创建带测试标签的短时日程，检查 Ytiv 当前状态与预计结束时间。
3. 每次只使用一个来源。切回时选「使用已保存的选择」。同一 CalDAV 连接成功读取或保存密码后，本次运行的目录查询和日程刷新共用内存中的凭据。退出应用、断开、替换或服务端拒绝认证后不再复用。主动「断开连接」仅清除该来源在本机的凭据及选择。要在服务端撤权，请按以下说明操作。

| 服务 | 连接和选择 | 撤权与限制 |
| --- | --- | --- |
| Google Calendar | 点「在浏览器中授权 Google Calendar」，使用有日历内容读取权的账号登录。勾选目标日历，包括有自定义显示名的日历 | 在 [Google 账号的第三方连接](https://myaccount.google.com/connections) 中移除授权。只提供忙闲信息的日历不支持标签匹配 |
| CalDAV | 按[直连说明](../../docs/usage.md#直连-caldav-日历)验证目录、勾选日历并确认。凭据保存在钥匙串 | 从服务商处撤销专用密码。要求服务器展开重复日程 |

## 运行时刷新和隐私

按[切换与恢复说明](../../docs/usage.md#切换来源和恢复连接)验证。CalDAV 正常每 1 分钟刷新日程，目录在内存中最多缓存 5 分钟。Google 日历正常每 5 分钟刷新。单次请求超时 15 秒，每个资源的完整分页共享 120 秒预算。服务拒绝访问令牌时可静默续期并重试一次。遇限流优先遵守 `Retry-After`，否则从 30 秒开始指数退避，最多五分钟。离线有效期包含睡眠，应用和浏览器扩展采用相同的安全截止，日程原结束时间仍保留给提早结束判断。

日历配置按连接保存资源 ID 和所选日历最近的名称，用于提示改名。调用失败只显示错误类别和状态码。标题、正文、解锁理由和授权令牌不进入普通配置或浏览器同步报文。单独断开未使用的来源不影响当前专注。

[返回仓库首页](../../README.md)
