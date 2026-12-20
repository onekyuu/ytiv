# Proposal

## Why

第四阶段先保护未访问的后台页面，避免专注开始时丢失草稿和播放位置。扩展和拦截页使用 Mac 应用的同一标识。

## What Changes

- 方案 A 仅在 Chrome 窗口获得焦点且标签被选中时检查，后台音视频继续播放。
- 工具栏、扩展管理页、弹窗和拦截页使用 Ytiv.icns 内的图标。

## Capabilities

### New Capabilities

- `focused-tab-blocking` 统一两端的聚焦检查和扩展图标。

### Modified Capabilities

主规格尚未归档。此变更取代第一阶段 A05、A06 和第三阶段 B03、B04 中的全窗口检查要求，保留历史验收记录。

## Impact

涉及 Chrome 扩展、双端打包、PRD、使用说明和隔离浏览器测试。保留扩展 ID、权限、通信及手动返回。
