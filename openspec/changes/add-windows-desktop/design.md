# Design

## Context

[第三阶段提案](proposal.md)的基线是 [PRD 第 5 节](../../../docs/PRD.md)规定的单机独立执行。当前 `apps/` 只有 macOS 客户端，[FocusCore](../../../packages/FocusCore/README.md) 是独立 Swift 包，Chrome 扩展使用 TypeScript 和 Manifest V3。第二阶段已交付 [macOS 云端读取实现](../../../apps/macos/Ytiv/CloudCalendarFeed.swift)和[自动验收记录](../add-cloud-calendar-sources/acceptance.md)，真实账号检查仍待执行。

本设计把 Windows 11 x64、标准用户、Google Chrome 和当前用户安装作为第一批验收范围。规划依据为仓库实现和下列官方文档，Windows 运行结果待实现后验证。

## Goals / Non-Goals

- 在 Windows 独立跑通「日程 → 唯一模式 → 应用和网站限制 → 到期或主动解除」。按[桌面规格](specs/windows-desktop/spec.md)提供状态、模式管理、设置与连接、拦截和解除入口。
- 保持跨平台决策一致，允许两台设备的授权、应用标识、模式顺序和放行状态不同。跨设备比较使用相同的合成输入。
- 本阶段限定当前交互用户的前台软拦截。后台进程、系统安全桌面、其他用户会话、全局网络过滤和强制防卸载均不在范围内。

## Decisions

### 1. Windows 原生桌面与规则一致性

选 C#、[.NET 10 LTS](https://learn.microsoft.com/en-us/dotnet/core/releases-and-support) 和 [WPF](https://learn.microsoft.com/en-us/dotnet/desktop/wpf/overview/)。选择这一组合便于直接处理窗口消息、通知区域与 UI 自动化。相比把 SwiftUI 宿主迁移到 Windows，独立客户端可避免跨语言桥接和给现有 Mac 发布链增加依赖。代价是两套规则实现需要持续做一致性回归。

| 计划落点 | 责任与依赖 |
| --- | --- |
| `apps/windows/Ytiv.Core` | 纯 `net10.0`。模式、日程选择、快照、名单、跳过和许可。接受明确时刻与输入，不访问注册表、网络或窗口 |
| `apps/windows/Ytiv.Desktop` | `net10.0-windows`。WPF、托盘、连接与调度、系统交互、配置和 Chrome 请求处理。唯一拥有当前专注状态 |
| `apps/windows/Ytiv.Host` | 独立控制台宿主。只做来源校验、帧校验和本机转发，桌面端退出时断开 |
| `apps/windows/tests/` 与 `fixtures/` | 前者放 Windows 测试和无保存风险的测试编辑器，后者放两端共享的纯数据和独立预期 |
| `extensions/chrome/` | 沿用一个发布包、扩展 ID、站点执行器和拦截页。按平台选择宿主 |

先从 [Swift 调度](../../../packages/FocusCore/Sources/FocusCore/FocusSchedule.swift)和[解除逻辑](../../../packages/FocusCore/Sources/FocusCore/FocusExceptions.swift)核对语义。复用[域名](../../../fixtures/domain-rules.json)和[协议](../../../fixtures/chrome-protocol.json)样例，增加 `fixtures/focus-timelines.json`。逐步描述输入、时间、期望模式、当前实例、下次切换及许可，期望独立写出。两端的测试都读取同一组数据，不能把任一端输出直接当作预期。

### 2. 常驻、配置与系统时间

用 [NotifyIcon](https://learn.microsoft.com/en-us/dotnet/api/system.windows.forms.notifyicon?view=windowsdesktop-10.0) 展示通知区域状态和菜单。关闭窗口隐藏，显式退出才释放图标、窗口监听、网络任务和通信。按用户与会话标识建立本机会话互斥和激活信号，重复启动唤回原窗口。可选登录启动使用 [HKCU Run](https://learn.microsoft.com/en-us/windows/win32/setupapi/run-and-runonce-registry-keys)，带引号的绝对路径和后台参数。值过长、系统禁用或写入失败时如实提示，不反复改写系统选择。

配置位于 `%LOCALAPPDATA%\Ytiv` 下，按版本分别管理模式、连接元数据与集成偏好。临时文件校验后在同卷替换，保留可恢复副本，读取失败时禁止覆盖。应用目标保存类型与稳定标识，显示名称单独维护。持久凭据按连接使用 [DPAPI 当前用户范围](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata)保护，独立于普通 JSON 和备份，断开时删除。无日程正文缓存、理由或完整网址日志。数据不从 Mac 自动导入。

用 UTC 绝对时刻选择日程，持续时间使用计入睡眠且不受手动调时影响的[系统中断时间](https://learn.microsoft.com/en-us/windows/win32/api/realtimeapiset/nf-realtimeapiset-queryinterrupttime)。订阅[唤醒](https://learn.microsoft.com/en-us/windows/win32/power/pbt-apmresumeautomatic)、[会话锁定与解锁](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change)和[系统改时](https://learn.microsoft.com/en-us/windows/win32/sysinfo/wm-timechange)，同时检测时区变化。锁定、挂起、失去按键或指针捕获时中止长按。恢复时先清理到期许可和过期日程，再发起异步读取。界面计时器只用于显示，不能把错过的秒数补成一次长按。

### 3. 第二阶段依赖与日历读取

以[提供商契约](../add-cloud-calendar-sources/provider-contracts.md)、[读取规格](../add-cloud-calendar-sources/specs/cloud-calendar-events/spec.md)和[来源切换规格](../add-cloud-calendar-sources/specs/calendar-connections/spec.md)为依据。Windows 端独立读取 HTTPS 接口，替换 Mac 专用回调和钥匙串。复用 [fixtures/calendars](../../../fixtures/calendars/) 下的三份合成响应和统一预期，参照 [ProviderTests](../../../apps/macos/YtivTests/ProviderTests.swift) 核对重载、授权复用与切换行为。发布前核对第二阶段最新契约并记录差异。

| 来源 | Windows 入口 | 要验证的差异 |
| --- | --- | --- |
| Google | [桌面 OAuth](https://developers.google.com/identity/protocols/oauth2/native-app)，系统浏览器、PKCE、环回回调 | 独立客户端配置、只读日历列表和事件、展开重复，改期保留原实例键 |
| Outlook | [MSAL.NET 系统浏览器](https://learn.microsoft.com/en-us/entra/msal/dotnet/acquiring-tokens/using-web-browsers)，桌面公共客户端注册 `http://localhost` 回调 | 委托 `Calendars.Read`，启用离线续期，访问所选 `calendarView`，保护令牌缓存，验证个人和组织账号权限差异 |
| Notion | 只读内部连接、共享数据库、数据源与属性选择 | 按第二阶段固定版本显式请求标题、日期和可选备注。仅覆盖定时页面，不能枚举 Notion Calendar 聚合视图 |

Windows 首次使用未配置且联动关闭。分别保存各来源的授权、日历选择和字段映射，另存唯一的生效来源和联动开关。同一 Google 或 Outlook 账号可多选日历，Notion 只选一个数据源。切回时复用原连接，令牌过期先静默续期，首次连接或明确失效且无法续期才要求交互授权。取消、临时断网或保存失败保留原选择和已保存的连接。

确认切换后停止旧读取、后台续期和重试，清理旧快照、许可与跳过记录，按新选择和原开关重算。旧授权缓存继续按连接隔离保存，迟到的凭据轮换只允许更新原连接的有效版本。关闭联动保留全部授权，主动断开只移除指定连接。断开当前来源时关闭联动，断开其他来源不影响当前专注。空集、离线或撤权均不自动切换。

仅当前来源的所选资源发布完整分页，实例键包含来源、连接、资源及原始实例身份。拒收旧请求版本，区分空集、撤权、限流与不完整结果。正常每五分钟刷新当前至未来七天，支持手动刷新。按第二阶段遵守退避和最迟十分钟失效，向 Chrome 下发真实结束与有效期中较早者。统一使用明确偏移或已验证时区，按 [.NET 时区说明](https://learn.microsoft.com/en-us/dotnet/api/system.timezoneinfo.findsystemtimezonebyid?view=net-10.0)保留 ICU 支持。不能解析的 IANA 时区和夏令时歧义不得默认为电脑时区。

### 4. 前台识别与软拦截

按[应用规格](specs/windows-app-focus/spec.md)，从 [AppsFolder](https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid) 和开始菜单发现候选，允许手选 EXE。普通 Win32 应用按规范化完整路径识别，打包应用使用可确认的 [AUMID](https://learn.microsoft.com/en-us/windows/win32/api/appmodel/nf-appmodel-getapplicationusermodelid)。选择时与运行时使用相同解析规则。路径迁移提示重选，无法消歧的共享宿主不得按宿主进程整体限制。Chrome 通过已识别的安装路径和实际运行实例关联，避免把同名任意程序视作 Chrome。

1. 在有消息循环的线程用 [SetWinEventHook](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwineventhook) 订阅 `EVENT_SYSTEM_FOREGROUND`，采用进程外回调并跳过自身。回调只排队，退出时在注册线程解除监听。专注变化、许可到期和 Chrome 降级也触发检查。
2. 重新读取[前台窗口](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getforegroundwindow)、所属进程和[可执行文件路径](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-queryfullprocessimagenamew)。跳过空句柄、其他会话、必要系统窗口、输入法、认证和自身。操作前再次确认窗口、进程身份、当前规则与许可。
3. 对可控受限窗口请求 [ShowWindowAsync](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-showwindowasync) 最小化。返回成功只代表已发起，通过 [IsIconic](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-isiconic) 或重新读取前台验证结果。失败显示覆盖不足。放行后仅在原窗口仍有效且用户希望返回时尝试恢复。[Windows 限制前台激活](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setforegroundwindow)，失败时提供任务栏提示，不循环抢焦点。

### 5. Chrome 与 Windows 宿主

按[浏览器规格](specs/windows-chrome/spec.md)，使用 [runtime.getPlatformInfo](https://developer.chrome.com/docs/extensions/reference/api/runtime) 给 [native.ts](../../../extensions/chrome/src/native.ts) 长连接和 [handshake.ts](../../../extensions/chrome/src/handshake.ts) 探测提供唯一选择。`win` 对应 `local.ytiv.windows`，`mac` 保持 `local.ytiv.mac`，其他平台明确未支持。弹窗 HTML 和脚本移除写死的 Mac 提示。保留清单密钥。当前 [构建脚本](../../../extensions/chrome/package.json)依赖 `cp`，改用 Node 文件复制，Windows 测试独立于 Bash、Xcode 与 DMG。

按 [Chrome Native Messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) 生成宿主清单，`allowed_origins` 仅为 `chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/`。将清单绝对路径写入 `HKCU\Software\Google\Chrome\NativeMessagingHosts\local.ytiv.windows` 的默认值，核查 32 位与 64 位注册表视图的优先级和冲突。启动校验来源，兼容 `--parent-window=0`。标准输入输出使用二进制流、四字节本机序长度和 UTF-8 JSON，继承请求 4096 字节、响应 1 MiB 上限，标准输出不写日志。

宿主与桌面端通过当前用户和会话专属本地命名管道交互，双方使用 [CurrentUserOnly](https://learn.microsoft.com/en-us/dotnet/api/system.io.pipes.pipeoptions?view=net-10.0) 并核验会话，拒绝远程连接。每条浏览器连接绑定一个客户端实例，断开后重新握手。按[本机协议](../../../extensions/chrome/README.md#本机协议)实现 `ping/pong`、每秒 `sync`、`state/clear` 和 `unlock/unlockResult`。修订只随规则变化递增，过期请求不能放行。探测不充当心跳，一个配置同步不证明所有配置受保护。保留超过十秒未同步的 Chrome 降级条件。

### 6. 分发与升级

按[分发规格](specs/windows-distribution/spec.md)为桌面和宿主分别产出 [.NET 自包含发布](https://learn.microsoft.com/en-us/dotnet/core/deploying/)的 `win-x64` 文件，使用 [Inno Setup 当前用户模式](https://jrsoftware.org/inno-setup/documentation/topic_setup_privilegesrequired.htm) 和[稳定 AppId](https://jrsoftware.org/inno-setup/documentation/topic_setup_appid.htm)制作安装包。程序位于 `%LOCALAPPDATA%\Programs\Ytiv`，扩展导出到 `%LOCALAPPDATA%\Ytiv\ChromeExtension`。安装包附校验文件、版本及真实签名状态，未签名内测版明确提示，不要求关闭系统保护。

用户主动启用 Chrome 集成后再注册。记录受管路径、版本和文件摘要，修复与移除前比较当前值。保留未知内容和主动停用记录。更新先检查主程序与宿主占用，请用户关闭或取消，禁止强杀浏览器。分阶段验证新文件后切换，失败恢复旧注册与可用版本。卸载在删除程序前处理凭据、登录启动与受管集成，模式可选保留。

## Risks / Trade-offs

- 两套规则可能发生偏差。对相同输入比较决策与边界，重点覆盖 Unicode 标签、同级排序、改期、重叠恢复、跨实例放行及域名边界。
- 企业策略可能禁止浏览器扩展、授权或登录启动。分别显示无法启用的能力，保留其他可用功能。高权限窗口和部分共享宿主只能提示。
- 非交互式构建不能证明窗口切换、未保存内容、睡眠和扩展可用。真实前台测试限定专用 Windows 账号、测试编辑器和隔离 Chrome 配置，禁止模拟规则影响开发者桌面。Chrome 的当前用户宿主注册由同一用户的浏览器配置共享，单独指定浏览器数据目录不能隔离注册表。安装器就绪前仅在一次性账号中用测试清单验证宿主，已有同名注册时停止该项测试并保留原值。
- 第二阶段接口可能调整。Windows 开发以可复用的行为与数据样例为准，真实平台授权和撤权分别记录，缺凭据不得勾选通过。

## Migration Plan

1. 在开发分支先落共享夹具与无外部依赖的规则测试，再接入桌面、提供商、窗口控制、Chrome 和安装器。Mac 保留现有包与宿主名。
2. 先在全新标准用户环境验证离线回放，再逐个做账号联调和两台设备独立执行检查。记录 Windows 构建号、架构、Chrome 与应用版本、签名状态和失败项。
3. 更新前保留已验证的上一版和非敏感配置备份。回退时停止本版本、恢复兼容配置并复核宿主路径。若仅撤回浏览器集成，保留模式和账号，指引用户手动移除各配置中的扩展。
