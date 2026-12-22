# Design

## Context

扩展的 `platform.ts` 按操作系统选宿主，`handshake.ts` 与 `native.ts` 分别负责探测和持续同步。Mac 的 `ChromeInstallation` 与 Windows 的 `HostRegistration` 目前只写 Chrome 注册。Mac 的 `FocusMonitor` 和 Windows 的 `BrowserSession` 使用单份最近同步状态，窗口识别也只覆盖 Chrome。

## Goals / Non-Goals

- 复用现有 Manifest V3 包、固定扩展 ID、网站规则和本机宿主程序。Edge 由用户按浏览器启用，Chrome 现有设置继续生效。
- 首版限定 macOS 和 Windows 的桌面稳定版，使用加载解压缩扩展的方式。暂不发布到扩展商店，不做其他 Chromium 浏览器、跨设备同步或标签页历史采集。

## Decisions

1. 按[微软 Native Messaging 文档](https://learn.microsoft.com/en-us/microsoft-edge/extensions/developer-guide/native-messaging)显式注册 Edge。Mac 使用用户目录 `~/Library/Application Support/Microsoft Edge/NativeMessagingHosts/`，Windows 使用 `HKCU\Software\Microsoft\Edge\NativeMessagingHosts\`。Windows 可能回退读取 Chrome 注册，因此要核对浏览器归属，移除 Edge 后不能继续借用 Chrome 通道。共用扩展导出目录，按浏览器记录启用和注册归属。
2. 优先为 Edge 选用独立宿主名称，仍使用现有平台的宿主可执行文件。探测和持续同步共用浏览器与平台判断。约定 Edge 消息携带明确的浏览器标识并在桌面端严格校验，兼容现有 Chrome v1 消息。标识只用于路由，不替代固定扩展来源、当前用户、会话、消息长度及内容校验。先以真实 Edge 验证解压加载后的 ID、启动参数和识别方式，避免只凭同一个扩展来源区分浏览器。
3. 分别记录探测、最近有效同步、私密窗口授权和断线计时。用实际浏览器身份匹配 macOS 的 `com.microsoft.edgemac` 与 Windows 的 Edge 桌面进程，排除 WebView2、更新器与后台辅助进程。单个配置同步仅代表该浏览器至少一个配置在线，不能证明所有配置均受保护。
4. 沿用同一设备、同一专注的应用规则、网站规则、页面摘要和主机名许可。浏览器应用临时放行只针对选中的应用。网站许可按既有规则对当前实例的同一主机名生效。重连、应用退出、模式切换及到期使用已有快照边界。若同时实施手动专注，复用最终生效模式及其截止。

## Risks / Trade-offs

- 同名注册、共享导出目录和旧版扩展会影响升级。只改动可确认归属的文件和注册项，遇冲突给出可恢复提示。旧扩展在 Edge 中无法可靠区分时提示升级并重新加载，不能把 Chrome 已连接当作 Edge 受保护的证据。
- 用户可能同时打开多个浏览器配置。界面需提醒每个配置单独安装，InPrivate 单独授权。保护范围由实际安装和授权决定，不能承诺覆盖未启用的浏览器。
