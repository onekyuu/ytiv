# Spec Delta

## ADDED Requirements

### Requirement: 仅重定向当前聚焦标签
扩展 SHALL 在启动恢复、规则变化、许可到期、标签激活、窗口聚焦和导航时只拦截实际聚焦窗口的选中受限标签。后台页面 MUST 保持原状。

#### Scenario: A05 与 B03 多窗口
- **WHEN** 两个窗口分别选中正在播放的 YouTube 和 B 站，聚焦 B 站时启用仅允许 ChatGPT 的模式
- **THEN** 只有 B 站跳转，视频继续播放，切回视频所在窗口才拦截视频

#### Scenario: A06 与 B04 导航及放行
- **WHEN** 受限网址在后台加载或放行到期，随后用户切到它
- **THEN** 后台不发生重定向，聚焦后按最新规则拦截。前台导航、刷新、后退和到期直接检查

#### Scenario: 失焦和快速切换
- **WHEN** Chrome 不在前台或异步检查期间标签已失焦
- **THEN** 不跳转，重新获得焦点时按最新规则判断

### Requirement: 统一图标
扩展 SHALL 使用 Mac 应用图标并保持本地离线可用。

#### Scenario: 安装和使用
- **WHEN** 两端安装扩展并打开弹窗和拦截页
- **THEN** 扩展管理、工具栏、弹窗、拦截页及其标签图标都来自 Ytiv.icns
