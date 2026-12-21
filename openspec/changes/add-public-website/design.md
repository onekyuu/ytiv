# Design

## Context

站点和个人网站共用域名。客户端直接向 Google 请求两项日历只读权限，使用本机回环地址接收授权回调。公开页面不参与认证。

## Decisions

- 仅发布 `website/ytiv/`。中文使用子目录首页，英文和日文分别使用 `en/`、`ja/`。各语言均以 `privacy/`、`terms/` 提供独立 HTML，保留原页面切换语言。站内地址限定在 `/ytiv/` 下。
- 使用原生 HTML、共享 CSS、系统字体和本地图标。日历示意图随页面语言显示 09:00 至 10:00 的写作安排。安装指引区分 macOS 和 Windows，指向仓库的最新发行版。无站点构建步骤、第三方资源或分析脚本。
- 政策分别描述桌面端、本机扩展与网站。依据[两端权限说明](../configure-desktop-oauth-clients/design.md)、[扩展数据说明](../../../extensions/chrome/README.md)及 [Google Workspace 用户数据政策](https://developers.google.com/workspace/workspace-api-user-data-developer-policy)编写。区分 Google 授权范围和应用内日历选择，提供清除和撤权路径。
- 使用现有 Node 测试入口核对三语链接及关键披露。以隔离浏览器核对样式、键盘与小屏布局。

## Risks / Trade-offs

静态页面独立分发，更新条款和联系方式时须同步三语。上线前按实际配置确认邮箱、日志、地域备案信息与政策日期。客户端授权前披露和真实 OAuth 验收另行检查。
