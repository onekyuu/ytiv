# 第二阶段第 8 组联合验收

## 验证范围

2026-12-19 在 macOS 27.2.1（Apple Silicon）、Xcode 26.2、Node.js 24.22.2 和 npm 11.19.1 执行。基线为 `c9c197b`，补充 [ProviderTests.swift](../../../apps/macos/YtivTests/ProviderTests.swift) 中的六步切换断言后重跑 Ytiv 单元测试。应用源码与已提交版本一致。

使用 `git archive` 导出基线，并将本次更新的测试文件复制到内置盘临时目录重跑。核对了仓库中的 Mac 工程、Swift 包、Chrome 扩展和测试样例共 114 个文件，内容与最终验收副本一致。Chrome 使用临时用户目录、Chrome for Testing 及本地拦截的合成网页。XCTest 使用临时配置和独立的合成凭据，前台拦截仅针对 YtivTestPad。没有向真实日历写入数据，没有发起真实账号登录或撤权。

## 自动用例与结果

按套件与用例名去重，以最后一次执行为准，共 **195 项通过，2 项跳过**。完整清单见[脱敏执行记录](automated-results.json)。没有把不同执行轮次的重复测试累计到通过数中。

| 套件 | 通过 | 跳过 | 备注 |
| --- | ---: | ---: | --- |
| FocusCore | 30 | 0 | SwiftPM |
| Ytiv | 122 | 2 | 以补充测试后的最终运行计数 |
| YtivUI | 23 | 0 | 含首次失败的单独复跑及三项条件联调 |
| Chrome 扩展单元测试 | 7 | 0 | 协议、域名、注册等 |
| Chrome for Testing | 13 | 0 | 9 项浏览器测试和 4 项真实宿主联调 |

首轮完整 YtivUI 运行返回失败，共 19 项通过、1 项失败、3 项跳过。`testDirectGrantReturnsToDraftAndExpiresWithoutSwitch` 在等待隐藏测试记事窗口时超时。原用例和应用未修改，单独复跑 108.6 秒通过，覆盖连续长按、返回原窗口、保留未保存内容和一分钟到期后重新拦截。无法从本轮证据确定首轮超时的具体原因。三个按环境跳过的界面用例随后分别通过真实宿主连接、网站放行和两段合成日程回放执行。

- Chrome 真实宿主联调验证了同步与超时提示、从网页申请后在 Mac 上长按放行以及两次专注之间可以访问网站。最后的退出测试耗时 186.4 秒，只终止专用测试实例。扩展在已知截止前保持限制，到期后留在拦截页，点击后才返回原网址。

- SwiftPM 验证完整标签边界、标签优先、同级排序、重叠恢复、相邻时段、规则快照和提前结束。
- Ytiv 验证三个来源的 UTC 等价时段、选定资源、重复例外、分页、调用失败、限流、旧回调、睡眠时间跨过离线截止、凭据轮换及 EventKit 映射。真实 Apple 日历的两个可选检查未配置专用日历，按测试约定跳过。
- `testConnectionThroughSelectionAndReadingUsesOnlySavedSource` 依次选择 Apple → Google → Outlook → Notion → Apple → Google。每步从临时目录重新载入来源和凭据，验证重新启用 Apple 时没有云端请求，切回 Google 无额外换码。同一模拟时段为 00:00–01:00 UTC，00:30 时选中旧模式，发往 Chrome 的安全截止为 00:40。断开 Outlook 后 Google 仍为当前来源，Notion 连接记录保留，旧模式文件逐字节未变。此测试覆盖配置重载与模拟接口，不代表真实服务验证。
- Chrome 扩展单元测试验证握手、协议、域名和宿主注册。浏览器自动化验证前后台标签、视频卸载、放行及到期、手动返回、不同配置、无痕、重连及离线工作进程重启。

## 复跑命令

以下命令从内置盘隔离副本根目录依次执行，测试宿主需要独占本机通信端口。

```sh
npm --prefix extensions/chrome ci --offline --no-audit --no-fund
npm --prefix extensions/chrome test
xcrun swift test --package-path packages/FocusCore
npm --prefix extensions/chrome run test:browser
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never build test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never test -only-testing:YtivUITests/AppInterceptionTests/testDirectGrantReturnsToDraftAndExpiresWithoutSwitch
npm --prefix extensions/chrome run test:connection
npm --prefix extensions/chrome run test:mac
npm --prefix extensions/chrome run test:exit
```

### 两段日程离线回放

未调用需要真实日历的 `test:calendar` 采集步骤。复用了现有 `CalendarReplay`、`testCalendarPairInMenuAndForeground` 和 `calendar pair` 浏览器测试。仅输入合成的 50 分钟专注、10 分钟休息和 50 分钟专注，调试客户端将各段缩放为 12 秒。前台窗口、菜单栏、真实宿主和 Chrome 均使用测试构建。

在内置盘隔离副本根目录创建下列两个文件，`synthetic-pair` 目录应预先创建。回放配置仅用于测试，勿复制到个人模式目录。

`synthetic-pair/intervals.json`

```json
[3000, 600, 3000]
```

`synthetic-pair/settings.json`

```json
{"temporaryAccessMinutes":3,"profiles":[{"id":"F21A4236-2E71-4893-B966-AA6F09D87FFD","name":"日语面试","tags":["#jp"],"calendars":["学习"],"isEnabled":true,"applicationMode":"allow","websiteMode":"allow","appIDs":["com.google.Chrome"],"domains":["chatgpt.com"]}]}
```

启动界面测试。当日志出现 `Open local.ytiv.testpad` 时，在同一副本的 `extensions/chrome` 目录运行下面第二条命令。两项测试需要同时运行，其他使用宿主的测试应等这两项退出后再运行。

```sh
TEST_RUNNER_YTIV_PAIR_DIRECTORY="$PWD/synthetic-pair" xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build -collect-test-diagnostics never test -only-testing:YtivUITests/AppInterceptionTests/testCalendarPairInMenuAndForeground
YTIV_TEST_PAIR=1 node --test --test-name-pattern='calendar pair' tests/chrome.integration.js
```

## 真实账号验收边界

本轮按用户要求只验收可自动验证的部分。Google 和 Microsoft 未提供桌面客户端注册信息，也未指定真实测试日历或 Notion 测试数据库。没有安装或登录第三方日历客户端。

| 项目 | 已有自动化证据 | 仍需真实环境 |
| --- | --- | --- |
| 8.2 Google | 合成授权和换码、重复实例改期、取消、只读请求范围和授权失效 | 测试账号网页创建及修改重复日程、真实授权和撤权，核对源事件未被改写 |
| 8.3 Outlook | 非默认日历、正文标签、例外、令牌轮换和权限错误 | 记录测试账号类型，用网页版验证实际日历、授权和撤权 |
| 8.4 Notion | 多数据源、字段选择、日期范围、单时刻跳过、分页和权限分类 | 共享专用数据库、真实字段联动和取消共享 |
| 8.5 切换链路 | 六步来源顺序、配置重载、授权复用、旧回调与故障、Chrome 截止、独立断开及原模式保留 | 使用真实账号、Apple 日历及系统睡眠唤醒串联验证，保留脱敏证据 |

8.2–8.5 按原任务保持未勾选。
