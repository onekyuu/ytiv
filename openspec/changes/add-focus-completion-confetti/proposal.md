# Proposal

## Why

在 macOS 上自然完成一段专注时，用短彩片给出清晰的完成反馈，关闭主窗口也能看到。

## What Changes

- 在鼠标所在屏幕播放 canvas-confetti 的 Realistic Look。设置中提供独立开关和预览。
- 仅在自然结束并进入空闲时触发。保持系统通知、调度和解除行为。

## Capabilities

### New Capabilities

- `focus-completion-confetti` 定义本机彩片的触发规则和呈现方式。

## Impact

仅涉及 macOS 客户端、随包离线资源与测试。Windows 和浏览器协议保持不变。
