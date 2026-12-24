# Tasks

## 1. macOS

- [x] 1.1 先通过 FocusMonitor 的可控时间线核对自然完成、去重、五秒边界、手动专注和切换，再实现一次性触发。
- [x] 1.2 先通过本机提醒入口核对开关持久化、通知独立性与减少动态效果，再实现偏好。
- [x] 1.3 先验证随包资源及实际预览，再接入离线 Realistic Look、透明面板与清理。
- [x] 1.4 更新使用说明，运行 Mac 回归、格式和规格检查。
- [ ] 1.5 在多显示器和其他应用的全屏空间实测焦点、点击穿透及效果范围。

## 验证记录

在仓库根目录运行，`$BUILD` 为隔离的临时构建目录。预览用例需要图形会话并关闭「减少动态效果」，仅在显式启用时显示面板。

```sh
TEST_RUNNER_YTIV_CONFETTI_TEST=1 xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" test
xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme YtivUI -destination 'platform=macOS,arch=arm64' -derivedDataPath "$BUILD" test -only-testing:YtivUITests/ProfileWindowTests/testSettingsExposeSchedulingPermissionChromeAndLoginControls
```

- 1.1 第一条命令追加 `-only-testing:YtivTests/FocusReminderTests -only-testing:YtivTests/FocusMonitorTests/testManualYieldsToCalendarAndResumesWithoutGrant`。首次运行时，`testCelebrateOnlyFreshIdleCompletion` 在零秒、五秒都未触发，`testSharedReminderTimeline` 的结束样例和手动专注恢复后结束也未触发。接入自然到期回调后 8 项通过。
- 1.2 仅筛选 `-only-testing:YtivTests/FocusReminderTests`。首次 `testCelebrationPreferencesAreIndependentOfNotifications` 在减少动态效果和重建设置后仍允许撒花。接入持久化和系统偏好后 8 项通过。
- 1.3 `-only-testing:YtivTests/FocusReminderTests/testConfettiPreviewDrawsAndDismisses` 首次找不到预览面板，第二条命令首次找不到开关。接入后两项通过。隔离测试检查了画布尺寸及非空像素、透明背景、焦点、忽略鼠标事件属性与自动消失。查看了仅包含本地动画的 WebKit 截图。未代替跨应用点击实测。
- 1.4 第一条命令全组 142 项，140 项通过，2 项 LiveCalendarTests 未配置专用日历而跳过。运行 `npm --prefix extensions/chrome run build` 和 `xcodebuild -quiet -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath apps/macos/build build` 成功。核对应用包中的 Confetti 目录与原文件一致。改动 Swift 文件的 `xcrun swift-format lint --strict`、`prettier --check apps/macos/Confetti/realistic.html`、`git diff --check` 和 `openspec validate --all --strict` 通过。

## 兼容性

本机离屏检查发现仅设置 `underPageBackgroundColor` 时空白区域仍不透明。当前依赖 WebKit 的非公开 `drawsBackground` 开关，缺少该设置方法时跳过动画，保留原有通知与调度。升级系统时复验透明背景。
