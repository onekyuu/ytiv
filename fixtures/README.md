# 共享测试样例

这里存放 [Swift 规则包](../packages/FocusCore/README.md)、[Mac 客户端](../apps/macos/README.md)和 [Chrome 扩展](../extensions/chrome/README.md)之间需要保持一致的测试数据。各模块的测试代码随模块维护。

- [域名样例](domain-rules.json)给出限制方式、域名名单、主机名和预期放行结果。FocusCore 和 Chrome 扩展共用这组样例。
- [通信样例](chrome-protocol.json)提供同步、规则、解除和放行请求以及无效数据。Mac 与 Chrome 测试由此核对同一份[通信协议](../extensions/chrome/README.md#本机协议)。
- [云端日历样例](calendars/)分别保留 Google、Outlook、Notion 的合成响应。以 [expected.json](calendars/expected.json) 为共同的独立预期，三个时段均为 UTC 00:00–01:00，Notion 选择「时间」和「备注」属性。实例 ID 使用简写，仅供测试。

预期结果依据需求规格独立写出。使用虚构数据，避免提交个人日程、浏览记录或解锁理由。

[返回仓库首页](../README.md)
