# Chrome 扩展

这里包含 TypeScript 编写的 Manifest V3 扩展及测试。在本目录运行 `npm ci` 和 `npm test` 构建并验证扩展，输出目录为 `dist/`。

Phase 1 的弹窗通过 Native Messaging 检查 [Mac 客户端](../../apps/macos/README.md) 是否可达。请按[仓库说明](../../README.md#使用独立-chrome-配置验证连接)注册和移除宿主。此阶段不读取标签页。

后续测试将使用[共享样例](../../fixtures/README.md)核对域名匹配和通信协议，在独立 Chrome 配置中验证后台标签页、连接中断和客户端退出后的到期解除。

[返回仓库首页](../../README.md)
