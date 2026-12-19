# Chrome 扩展

这里将存放 TypeScript 编写的 Manifest V3 扩展、本地拦截页及扩展测试。

扩展通过 Native Messaging 从 [Mac 客户端](../../apps/macos/README.md) 接收生效规则和截止时间，检查已打开的标签页和新访问的网站。受限页面在原标签页中重定向，限制解除后由用户选择是否返回原网址。

测试使用[共享样例](../../fixtures/README.md)核对域名匹配和通信协议，在独立 Chrome 配置中验证后台标签页、连接中断和客户端退出后的到期解除。

[返回仓库首页](../../README.md)
