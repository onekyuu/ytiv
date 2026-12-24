# Design

## Context

现有结束提醒会在五分钟内补发，连续专注也会通知。庆祝动画只在刚完成且进入空闲时播放。

## Decisions

复用 FocusMonitor 已判定并去重的自然结束，在同一次重算内按最新结束时间检查五秒窗口。独立保存本机偏好，预览与自动播放共用呈现逻辑。遵循系统减少动态效果设置。

非激活透明面板覆盖鼠标所在屏幕。WebKit 只运行随包的 canvas-confetti 和固定的 [Realistic Look 参数](https://www.kirilv.com/canvas-confetti/#realistic)，不接收日程数据。使用五组共 200 片，起点为横向居中、距顶部 70%。

## Risks / Trade-offs

不同显示器与全屏空间的窗口层级需要实机验证。动画结束或超时必须释放面板，失败不阻塞调度。
