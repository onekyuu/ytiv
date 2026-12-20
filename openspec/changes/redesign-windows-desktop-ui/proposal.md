# Proposal

## Why

用户在 Mac 和 Windows 之间切换时，应能沿用相同的操作路径查看当前状态、管理模式和办理放行。Windows 端以[当前 macOS 界面](../../../apps/macos/Ytiv/ProfileWindow.swift)为布局和交互基准，使用 WPF UI 呈现 Windows 原生风格的控件。

## What Changes

- 主窗口使用双栏。左侧依次为「当前状态」、按用户顺序排列的具体模式，底部固定「新建模式」和「设置与连接」。右侧显示当前状态或所选模式详情。
- 模式详情直接列出触发条件和限制规则，提供启停、复制、编辑和确认删除。新建与编辑共用弹窗，保存才提交，取消不留下空模式。侧栏支持右键菜单、拖动和键盘调序。
- 「设置与连接」集中日历、Chrome、放行时长、提醒和启动选项。选择来源、安装与修复 Chrome 进入二级弹窗。联动、提醒和登录启动立即应用，放行时长点「完成」保存。
- 当前状态突出日程、模式、倒计时和结束时间，直接展示有效名单。拦截提示提供「继续专注」与定向放行。手动放行在弹窗内选择网站或应用，提前结束使用独立确认流程。
- 保留 Windows 的托盘、配置恢复、应用目录、浏览 EXE、手填标识、返回原窗口和 Chrome 集成管理。支持系统主题、高对比度、键盘和不同缩放比例。

## Capabilities

### New Capabilities

- `windows-desktop-ui` 约束 Windows 与 macOS 共有的布局、入口、操作顺序和反馈，以及 Windows 专有能力的可达性。

### Modified Capabilities

无。主规格尚未归档。沿用[Windows 桌面](../add-windows-desktop/proposal.md)、[专注提醒](../add-focus-end-notifications/proposal.md)和[精简安装包](../reduce-windows-installer-size/proposal.md)的业务约束。

## Impact

后续实施仅在 `apps/windows/Ytiv.Desktop` 引入 WPF UI，调整视图、交互与提交时机，同步更新 Windows 测试和使用说明。复验旧配置、单文件发布及安装包体积。保留 .NET 10、WPF、配置格式、凭据保护、调度、名单匹配、前台干预、解除规则和 Chrome 协议。无需数据迁移，macOS、扩展、宿主和安装器界面不变。
