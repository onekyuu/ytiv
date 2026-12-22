# Chrome 和 Microsoft Edge 扩展

Ytiv 通过 Manifest V3 扩展执行网站限制。使用前请保存可能受影响页面中的草稿。建议先用[临时 Chrome 配置](../../docs/macos-development.md#使用独立-chrome-配置验证连接)验证。

## Windows 与 Mac

在「设置与连接 → 安装与修复浏览器扩展」分别选择 Chrome 或 Microsoft Edge。Mac 默认准备 Chrome 集成，Edge 需要手动启用。Windows 点「启用或修复集成」。在 `chrome://extensions` 或 `edge://extensions` 启用开发者模式，加载解压缩的扩展。Windows 路径为 `%LOCALAPPDATA%\Ytiv\ChromeExtension`，Mac 的路径见下节。两款浏览器共用一个目录，升级后分别重新加载。

核对弹窗显示「当前配置正在同步」。每个配置都要单独加载，另行授予无痕或 InPrivate 访问权限。每个浏览器显示最近同步配置的状态。网站限制期间，已启用集成且应用规则允许的浏览器正在运行、连续超过十秒未同步时，仅临时限制掉线的浏览器。恢复同步后按当前规则执行。移除一端集成会保留另一端使用的文件。

探测和持续同步使用相同宿主。Chrome 使用 `local.ytiv.mac` 或 `local.ytiv.windows`，Edge 使用 `local.ytiv.mac.edge` 或 `local.ytiv.windows.edge`。Edge 的 ping、sync 和 unlock 比原版 v1 多传 `"browser":"edge"`，Chrome 保持原消息。浏览器标识仅用于区分状态，宿主仍需校验扩展 ID。

## Mac 安装与检查

1. 把 DMG 中的 Ytiv 拖到「应用程序」，推出磁盘映像后启动。应用把内置的 `Contents/Helpers/YtivHost` 注册到当前用户的 Google Chrome，并将扩展导出到 `~/Library/Application Support/Ytiv/ChromeExtension`。
2. 在 Ytiv「设置与连接 → 安装与修复浏览器扩展」里点「复制文件夹路径」。选择浏览器并启用集成，在 Chrome 打开 `chrome://extensions` 或在 Edge 打开 `edge://extensions`，启用开发者模式，点「加载未打包的扩展程序」。在文件选择窗口按 ⇧⌘G，粘贴路径并选中该文件夹。
3. 扩展 ID 应为 `kkjebfhpdhgdkgkfkbekpjmmgdfheonn`。每个配置文件都需单独加载。如需保护无痕窗口，请在扩展详情开启无痕访问。打开 Ytiv 的「设置与连接」，对应浏览器扩展显示绿色「已连接」且最近同步时间持续更新时，说明至少有一个配置正在同步。无痕授权单独显示。
4. 「未连接」表示本次启动尚未收到有效同步。「已断开」表示曾收到同步，随后连续超过 10 秒没有更新。打开对应浏览器，在扩展管理页确认 Ytiv 已启用。覆盖升级后按提示重新加载扩展。若文件缺失，重启或点「修复连接」。若同名注册或扩展文件已被其他程序修改，Ytiv 会保留原内容，请先确认来源再备份处理。
5. 在目标浏览器的各配置中移除扩展，然后在 Ytiv 选择「移除集成」。应用保留专注模式及停用记录，重新打开不会自动安装，可随时手动恢复。

开发版仍可按[临时配置说明](../../docs/macos-development.md#使用独立-chrome-配置验证连接)使用脚本注册。早期版本若已手动注册，先在仓库根目录用 `node extensions/chrome/scripts/host.js remove "$host"` 移除原注册，`host` 须指向当时注册的绝对路径。此脚本不会移除新版应用管理的注册。

## 数据与权限

- `nativeMessaging` 连接本机宿主。`tabs` 获取顶层网址、仅重定向获授权且聚焦窗口中的选中受限标签页。后台导航和媒体播放保持原状，切回时复核。扩展不向网页注入脚本。
- `storage` 在当前浏览器会话中保存规则和按标签标识区分的原网址，关闭标签时清理对应记录。`alarms` 唤醒后台进程重新核对截止时间。浏览器完全退出、扩展停用或重新加载后，会话数据可能丢失。
- 未授权的无痕窗口和未启用的配置文件不受覆盖。桌面端收到某个配置的同步无法证明其他配置也受保护。

构建时从 Mac 的 `apps/macos/Ytiv/Ytiv.icns` 提取内嵌的 32、64 和 128 像素 PNG，供工具栏、扩展管理页、弹窗和拦截页离线使用。两端安装包都应带上这三份文件。

## 本机协议

版本 1 使用 Native Messaging 长连接，每帧为四字节本机字节序长度和 UTF-8 JSON。宿主核对扩展来源，请求上限 4096 字节，回复上限 1 MiB。每条连接绑定一个客户端进程。[共享样例](../../fixtures/chrome-protocol.json)包含双方测试使用的消息。

| 消息 | 含义 |
| --- | --- |
| `sync` | 扩展每秒发送版本和当前配置的无痕授权状态。首次连接和重连都请求完整快照。 |
| `state` | 桌面端返回进程标识 `instance`、修订号 `revision`、模式名称、网站名单类型和域名、截止时间 `endMs` 及按准确主机名索引的许可截止时间 `grants`。时间均为 Unix 毫秒。 |
| `clear` | 没有有效网站限制时，桌面端返回版本、进程标识与修订号。扩展移除规则，保留版本信息和仍打开的拦截页。 |
| `unlock` | 扩展仅发送版本、当前进程标识、修订号和目标主机名。桌面端复核规则，返回 `unlockResult`。接受请求只打开长按界面，实际放行由后续快照确认。 |
| `ping` | 弹窗在未同步时单独探测本机通信。收到 `pong` 只能证明宿主可达。 |

仅白名单快照可带 `pageHashes`，每条为[标准化页面](../../docs/usage.md#只允许指定网页或视频) UTF-8 字节的 SHA-256 摘要（64 位小写十六进制）。域名和页面命中任一即可访问。桌面只发送已配置页面的摘要，扩展就地计算当前地址的摘要，不回传访问地址或摘要。旧快照按域名生效，旧扩展会忽略新增页面，请更新后重新加载扩展。

扩展忽略旧端口和同连接中的其他客户端实例、重复或乱序修订及畸形快照。断线期间沿用已知规则并自动重连，按本地截止时间处理到期。日历标题、备注、解锁理由和完整网址不经过本机协议。

## 测试

在 Mac 的本目录运行 `npm run build`，指定 `CHROME_FOR_TESTING` 和 `YTIV_EDGE_EXE` 为两个浏览器的可执行文件路径，执行 `bash scripts/test-mac.sh dual`。该场景用临时配置启动手动专注，验证两边同步及关闭 Edge 后 Chrome 仍在线。

在此目录执行 `npm ci`、`npm test`。Windows 使用 `npm.cmd`。下列浏览器联调脚本使用 Mac 的目录注册方式，不可直接用作 Windows 宿主验收。Windows 请使用一次性账号和独立浏览器配置，核对没有同名注册再启用，完成后仅移除本次创建的文件与注册。浏览器测试使用 Playwright Core 和 Chrome for Testing，可通过 `CHROME_FOR_TESTING` 指定本机可执行文件，或用 `npx playwright-core install chromium` 准备匹配版本。网站内容由测试本地提供。

- `npm run test:browser` 默认使用独立浏览器配置和 Mac 测试宿主。按 [Windows 联合回放](../../docs/windows-development.md#7-联合回放)设置 `YTIV_TEST_PORT=1`，可在临时扩展副本用合成端口覆盖导航、多窗口视频、手动返回、放行、重连与离线到期。此模式不验证原生宿主注册。
- 在 Mac 上用 `YTIV_HEADED=1 node --test --test-name-pattern="policy switch" tests/chrome.integration.js` 验证两个真实窗口之间的焦点切换。无界面测试通过关闭前一窗口并选中后台标签复核。
- `YTIV_TEST_CALENDAR=test npm run test:calendar` 使用[两段日程联合回放](../../docs/macos-development.md#两段日程联合回放)检查专注、休息和结束时的菜单栏、前台窗口及标签页。
- `npm run test:connection` 保持 Mac 设置窗口打开，验证真实扩展连接、最后同步时间和关闭浏览器后的超时提示。
- `npm run test:mac` 通过 Xcode 窗口测试启动模拟日程，使用真实宿主从网页申请放行并连续按住 31 秒。保持桌面解锁，运行期间请勿操作测试窗口。
- `npm run test:exit` 需要先构建 Debug 客户端和宿主。仅停止临时启动的客户端，等待模拟日程的 3 分钟期限，验证手动返回。

- `npm run test:distribution` 从[本地生成的 DMG](../../docs/macos-development.md#构建与验证-dmg)检查安装、覆盖更新和真实浏览器连接。

除测试宿主的独立浏览器测试外，请先退出其他 Ytiv 实例，并逐条运行，避免争用本机端口。

[返回仓库首页](../../README.md)
