# 共享测试样例

这里存放 [Swift 规则包](../packages/FocusCore/README.md)、[Mac 客户端](../apps/macos/README.md)和 [Chrome 扩展](../extensions/chrome/README.md)之间需要保持一致的测试数据。各模块的测试代码随模块维护。

- [域名样例](domain-rules.json)给出限制方式、域名名单、主机名和预期放行结果。FocusCore 已使用这组样例，扩展将在接入网站限制时复用。
- 通信样例给出消息、先前状态和预期结果，覆盖正常同步、旧消息和重连。

预期结果依据需求规格独立写出。使用虚构数据，避免提交个人日程、浏览记录或解锁理由。

[返回仓库首页](../README.md)
