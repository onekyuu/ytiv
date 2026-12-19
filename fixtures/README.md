# 共享测试样例

这里将存放 [Swift 规则包](../packages/FocusCore/README.md)、[Mac 客户端](../apps/macos/README.md)和 [Chrome 扩展](../extensions/chrome/README.md)之间需要保持一致的测试数据。各模块的测试代码随模块维护。

- 域名样例同时给出名单、访问目标和预期结果。例如屏蔽 `youtube.com` 时，`www.youtube.com` 受限，`notyoutube.com` 仍可访问。
- 通信样例给出消息、先前状态和预期结果，覆盖正常同步、旧消息和重连。

预期结果依据需求规格独立写出。使用虚构数据，避免提交个人日程、浏览记录或解锁理由。

[返回仓库首页](../README.md)
