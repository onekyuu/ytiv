# Chrome 扩展

Ytiv 通过 Manifest V3 扩展执行网站限制。使用前请保存可能受影响页面中的草稿。建议先用[临时 Chrome 配置](../../README.md#使用独立-chrome-配置验证连接)验证。

## 安装与检查

1. 按[仓库构建步骤](../../README.md#构建与测试)生成 `Ytiv.app`、`YtivHost` 和 `extensions/chrome/dist/`。扩展和宿主应来自同一版本。
2. 日常使用时，将宿主放在固定的本机路径。以下命令从仓库根目录运行，注册到当前用户的 Google Chrome 数据目录。脚本只接受本扩展的固定来源，拒绝覆盖已有注册。

```sh
host="$HOME/Library/Application Support/Ytiv/YtivHost"
mkdir -p "$(dirname "$host")"
cp -n apps/macos/build/Build/Products/Debug/YtivHost "$host"
node extensions/chrome/scripts/host.js install "$host"
open apps/macos/build/Build/Products/Debug/Ytiv.app
```

3. 在每个需要保护的 Chrome 配置文件中打开 `chrome://extensions`，启用开发者模式，加载已解压的 `extensions/chrome/dist/`。扩展 ID 应为 `kkjebfhpdhgdkgkfkbekpjmmgdfheonn`。若需覆盖无痕窗口，在扩展详情中开启「在无痕模式下启用」。
4. 查看扩展弹窗的连接状态。若没有同步，请依次检查 Ytiv 是否运行、扩展是否启用、注册文件指向的宿主是否可执行。重建扩展后在扩展管理页重新加载。排查期间如 Chrome 被切离，可在 Mac 提示中临时放行 Chrome。
5. 卸载前先结束专注并返回需要的网页。在各配置文件移除扩展，然后执行 `node extensions/chrome/scripts/host.js remove "$host"`。脚本检查注册内容一致才删除。更新宿主时先解除注册，再换用新构建的宿主并重新注册。

## 数据与权限

- `nativeMessaging` 连接本机宿主。`tabs` 获取顶层网址、检查所有授权窗口并更新受限标签页。扩展不向网页注入脚本。
- `storage` 在当前浏览器会话中保存规则和按标签标识区分的原网址，关闭标签时清理对应记录。`alarms` 唤醒后台进程重新核对截止时间。浏览器完全退出、扩展停用或重新加载后，会话数据可能丢失。
- 未授权的无痕窗口和未启用的配置文件不受覆盖。Mac 收到某个配置的同步无法证明其他配置也受保护。

## 本机协议

版本 1 使用 Native Messaging 长连接，每帧为四字节本机字节序长度和 UTF-8 JSON。宿主核对扩展来源，请求上限 4096 字节，回复上限 1 MiB。每条连接绑定一个客户端进程。[共享样例](../../fixtures/chrome-protocol.json)包含双方测试使用的消息。

| 消息 | 含义 |
| --- | --- |
| `sync` | 扩展每秒发送版本和当前配置的无痕授权状态。首次连接和重连都请求完整快照。 |
| `state` | Mac 返回进程标识 `instance`、修订号 `revision`、模式名称、网站名单类型和域名、截止时间 `endMs` 及按准确主机名索引的许可截止时间 `grants`。时间均为 Unix 毫秒。 |
| `clear` | 没有有效网站限制时，Mac 返回版本、进程标识与修订号。扩展移除规则，保留版本信息和仍打开的拦截页。 |
| `unlock` | 扩展仅发送版本、当前进程标识、修订号和目标主机名。Mac 复核规则，返回 `unlockResult`。接受请求只打开长按界面，实际放行由后续快照确认。 |
| `ping` | 弹窗在未同步时单独探测本机通信。收到 `pong` 只能证明宿主可达。 |

扩展忽略旧端口和同连接中的其他客户端实例、重复或乱序修订及畸形快照。断线期间沿用已知规则并自动重连，按本地截止时间处理到期。日历标题、备注、解锁理由和完整网址不经过本机协议。

## 测试

在此目录执行 `npm ci`、`npm test`。浏览器测试使用 Playwright Core 和 Chrome for Testing，可通过 `CHROME_FOR_TESTING` 指定本机可执行文件，或用 `npx playwright-core install chromium` 准备匹配版本。网站内容由测试本地提供。

- `npm run test:browser` 使用独立浏览器配置和测试宿主，覆盖导航、多窗口视频、手动返回、放行、重连与离线到期。
- `YTIV_TEST_CALENDAR=test npm run test:calendar` 使用[两段日程联合回放](../../README.md#两段日程联合回放)检查专注、休息和结束时的菜单栏、前台窗口及标签页。
- `npm run test:mac` 通过 Xcode 窗口测试启动模拟日程，使用真实宿主从网页申请放行并连续按住 31 秒。保持桌面解锁，运行期间请勿操作测试窗口。
- `npm run test:exit` 需要先构建 Debug 客户端和宿主。仅停止临时启动的客户端，等待模拟日程的 3 分钟期限，验证手动返回。

后三项请先退出其他 Ytiv 实例，并逐条运行，避免争用本机端口。

[返回仓库首页](../../README.md)
