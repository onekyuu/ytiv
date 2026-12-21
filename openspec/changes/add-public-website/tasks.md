# Tasks

## 1. 三语静态页面

- [x] 1.1 先测三语首页的日历、平台和发行入口，确认缺页失败，再添加首页和本地素材，复跑（W01）。
- [x] 1.2 先测从首页打开同语种的两份文档和关键披露，确认缺失失败，再补齐三语政策与条款，复跑（W02）。
- [x] 1.3 先测九个页面的同页语言切换及资源路径，确认缺失失败，再接入导航，复跑（W03）。
- [x] 1.4 先测首页写作日程，再替换三语示例和旧截图，复验明暗主题和小屏布局（W04）。
- [x] 1.5 先测页脚和政策邮箱，再移除页脚联系方式，复验六份文档的邮件链接（W05）。

## 2. 验收

- [x] 2.1 补充部署说明，本地检查子目录访问、窄屏、深色和键盘交互，运行仓库回归及 OpenSpec 校验。
- [ ] 2.2 由维护者确认邮箱收信、核对托管和政策信息并部署，在公网复验三个 Google 品牌地址、域名验证及授权前披露。

## 验证记录

逐项运行 `node --test .github/tests/website.test.mjs`。

- W01　`Ytiv home pages explain calendar access and offer both desktop releases` 首次找不到 `website/ytiv/index.html`，新增首页后 1 项通过。
- W02　`Each home links to local privacy disclosures and terms` 首次缺少 `/ytiv/privacy/` 链接，接入两份文档后 2 项通过。
- W03　`Language links preserve the page and all resources stay under /ytiv/` 首次无法从中文首页切到英文。补齐导航，修复条款摘要中误嵌的 HTML，按网页显示规则合并断言中的空白后 3 项通过。
- W04　`Home pages illustrate an hour of writing` 首次未找到写作标签。三语页面改用一小时写作示例和日历示意图后 4 项通过。
- W05　`Footers link to both policies without a developer contact` 首次检测到首页页脚有联系方式，`Each home links to local privacy disclosures and terms` 未找到指定邮件链接。移除页脚联系栏并把邮箱写入政策正文后 5 项通过。停用本机服务后，通过 Playwright 路由从磁盘加载文件，在以下 3 种浏览器和 4 个宽度下离线复验 9 页。108 组均未发现页面或日程块溢出、邮箱链接不符或页脚残留。
- 按[预览说明](../../../website/README.md)启动本机服务。Playwright 1.58.2 的 Chromium、WebKit、Firefox 在禁用 JavaScript 时检查 320、390、1024、1440 像素宽度，覆盖浅色和深色。共 108 个页面与视口组合通过。验证语言切换、页脚导航、键盘开关下载提示、横向溢出及本地资源加载。
- `npm --prefix .github test` 28 项通过，`openspec validate --all --strict` 12 项通过。仓库仍为私有，匿名访问 GitHub 发行页返回 404。维护者确认保留链接，公开后复验。未部署或提交 OAuth 审核。
