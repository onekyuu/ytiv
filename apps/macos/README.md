# macOS 客户端

这里包含 Ytiv 的 Xcode 工程、SwiftUI 界面、Native Messaging 宿主和 Mac 端测试。

应用级的 `AppRuntime` 持有模式库、调度器和菜单栏入口，窗口关闭不会停止调度。启用日历联动后，`CalendarFeed` 在独立 actor 中读取未来七天内及当前仍在进行的事件，转换为 [FocusCore](../../packages/FocusCore/README.md) 的输入。重复日程用条目标识和原定发生时间区分实例。

`FocusMonitor` 以实际时间计算剩余秒数，按下一次状态变化、日历通知和唤醒事件重算，并定期刷新查询窗口。权限丢失时清空当前会话和规则快照，旧请求的结果不会覆盖新状态。日历只读检查与自动联动分开控制。

客户端通过本地消息端口响应 [Chrome 扩展](../../extensions/chrome/README.md)的连接检查和同步。`ChromeSession` 在主线程读取专注快照，验证网站放行请求并打开已有的长按界面。`FocusMonitor` 负责同步超时与临时许可，`ApplicationGuard` 按当前判定切离 Chrome。协议及运行步骤见[扩展说明](../../extensions/chrome/README.md)。登录启动使用系统的 `SMAppService.mainApp`，测试用隔离的注册状态替代真实登录项。

临时放行和提前结束共用调度器中的单次专注状态。日历起止使用系统时间，长按、等待与放行到期使用单调时钟。提前结束只从本地调度输入中排除当前实例，其他重叠日程立即重新参与匹配。许可和跳过记录仅保留在内存中。

`ApplicationGuard` 监听前台激活通知和日程、临时许可变化，按实时前台进程检查 `FocusMonitor` 的应用判定。受限时尝试隐藏并切回当前状态页。只有本次日程中的单应用许可才会触发返回原进程，普通关闭提示和日程结束不会自动重新打开应用。

界面测试使用独立的 `YtivTestPad` 目标验证隐藏、未保存内容保留和许可到期。此目标仅供 `YtivUI` 测试使用。测试中包含真实长按及等待，运行时请勿切换前台窗口。

发行版将宿主和编译后的扩展放入应用包。首次从系统或用户的 Applications 目录启动后，`ChromeInstallation` 管理当前用户的宿主注册、扩展目录和安装记录。设置页区分本机安装与实际连接。Debug 客户端仅在指定隔离测试目录的安装测试中启用自动安装，普通调试不改动日常 Chrome 配置。构建前请先编译扩展，详见[打包命令](../../README.md#生成分享包)。

## 云端日历开发配置

第二阶段第 1、2 组提供来源配置、凭据、授权会话和 HTTP 基础。Google、Outlook 的请求拼装、换码接口、日历读取及选择界面由后续任务接入。目前实际调度仍使用 Apple 日历。默认测试使用[合成数据](../../fixtures/calendars/)，无需安装日历客户端或准备个人账号。

- **Google**　在 Google Cloud 测试项目启用 Calendar API，设置 OAuth 同意屏幕。外部应用处于测试状态时将专用测试账号加入测试用户。按[桌面应用授权文档](https://developers.google.com/identity/protocols/oauth2/native-app)创建「桌面应用」客户端。回调为 `http://127.0.0.1:<临时端口>/`。仅请求 `https://www.googleapis.com/auth/calendar.calendarlist.readonly` 和 `https://www.googleapis.com/auth/calendar.events.readonly`，用于选择日历及读取标题和备注。
- **Microsoft**　在 Microsoft Entra 的应用注册中选择需要测试的个人及组织账号类型。按[桌面公共客户端说明](https://learn.microsoft.com/en-us/entra/identity-platform/scenario-desktop-app-configuration)在「移动和桌面应用程序」平台注册 `http://localhost`，系统浏览器运行时使用临时端口。为专用测试用户配置委托权限 `Calendars.Read` 和 `offline_access`。基础读取权限不含正文，组织策略可能要求管理员同意。不要设置应用级日历权限。
- 两种流程均由系统浏览器发起，使用一次性 state 和 PKCE S256，换码时复用同一次请求的完整回调 URL。客户端 ID 为公开标识。不要把客户端密钥、令牌或含密钥的下载文件加入工程。

在仓库根目录构建时以自己的客户端 ID 替换下面两个示例。也可以在 Xcode 的本地构建设置中提供同名值。未填写的 ID 不可用于授权，Apple 日历不受影响。

```sh
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -configuration Debug \
  -derivedDataPath apps/macos/build \
  YTIV_GOOGLE_CLIENT_ID=demo.apps.googleusercontent.com \
  YTIV_MICROSOFT_CLIENT_ID=00000000-0000-4000-8000-000000000001 build
```

构建后用 `plutil -extract YtivGoogleClientID raw apps/macos/build/Build/Products/Debug/Ytiv.app/Contents/Info.plist` 核对 Google ID，换用 `YtivMicrosoftClientID` 核对 Microsoft ID。普通配置 `calendar-source.json` 保存联动开关、当前来源及各连接的资源选择。令牌仅写入系统钥匙串。切换保留已有授权，主动断开仅移除指定连接。自动化测试使用独立随机服务名和合成令牌，回调测试只访问本机临时端口。

[返回仓库首页](../../README.md)
