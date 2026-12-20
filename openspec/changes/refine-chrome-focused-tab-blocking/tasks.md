# Tasks

## 1. 聚焦拦截

- [x] 1.1 先用隔离多窗口播放测试确认旧实现卸载后台视频，再仅检查聚焦窗口并在切回时拦截。
- [x] 1.2 先测后台导航、放行到期后切换标签及失焦竞态，再接入激活监听与重定向前复核。

## 2. 图标与验收

- [x] 2.1 先测构建产物缺图，再提取 Mac 图标，接入扩展、页面和两端打包。
- [x] 2.2 回归隔离浏览器、更新说明并核对 Mac 内嵌文件。
- [ ] 2.3 Windows 实机安装及跨应用切换、无痕复验。
- [x] 2.4 先测拦截页页眉和标签标题，再将页面品牌文案统一为「Your Time is Valuable」，复核临时放行、解除限制及无痕窗口。

## 验证记录

在 extensions/chrome 中使用 Node 24.22.2、TypeScript 5.9.3、Playwright Core 1.64.0，浏览器仅使用独立临时配置和合成网页。

| 任务 | 测试及首次失败 | 实现后复跑 |
| --- | --- | --- |
| 2.4 | `node --test --test-name-pattern="return stays locked" tests/chrome.integration.js` 中 `return stays locked across modes and restores only the clicked tab` 首次读到旧页眉「Ytiv」 | `npm test` 12 项、`node --test tests/chrome.integration.js` 10 项通过。受限和可返回时的标题、放行提示及无痕窗口均显示新文案。 |
| 1.1 | `node --test --test-name-pattern="policy switch" tests/chrome.integration.js` 的 `a policy switch preserves background playback until window focus` 在旧代码下实际得到拦截页，后台视频已被卸载 | `YTIV_HEADED=1 node --test --test-name-pattern="policy switch\|background navigation\|unlock sends" tests/chrome.integration.js` 三项通过。切回前播放时间推进，切回后原播放器卸载 |
| 1.2 | `node --test tests/focus.test.js` 的 `only the focused tab redirects, including after a focus race` 初次在失焦时仍重定向。复查发现读取窗口全部标签，补测不请求 populate 时失败 | 改为仅查询选中标签并核对窗口，存址后复核。上述用例和浏览器的 `background navigation waits for activation and foreground grants expire`、`unlock sends only this hostname, and expiry rechecks the open tab` 通过 |
| 2.1 | `node --test tests/manifest.test.js` 的 `extension and both pages use embedded Mac app icons` 首次缺少 32 像素图标 | `npm test` 12 项通过。逐字节确认 PNG 来自 Mac 图标，浏览器两页的图片均加载为 128 像素 |
| 2.2 | `node_modules/.bin/tsc --noEmit`、`npm run test:browser`、`bash scripts/verify-release.sh build/phase4/Build/Products/Release/Ytiv.app`（最后一条在 apps/macos 执行） | 类型检查通过，隔离 Chrome 10 项通过，包含无痕、离线到期、重连及手动返回。通用版签名、宿主、资源校验和三张图标逐字节比较通过 |

首次沙箱未能启动 Chrome，放行隔离测试后才记录行为失败。无界面 Chrome 的多窗口激活与真实桌面不同，单独复跑了有界面窗口切换。Windows 安装、实机焦点及无痕仍需复验。
