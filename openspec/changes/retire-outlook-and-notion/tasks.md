# Tasks

## 1. 平台与迁移

- [x] 1.1 从 Mac 旧版配置载入入口验证来源、当前选择、联动和凭据清理。先复现旧来源仍可选，再删除专用读取和授权，复验 Google、Apple、取消和重启（R01–R04）。
- [x] 1.2 从 Windows SettingsStore 读入三种旧编号，验证保留 Google 及模式，移除旧连接并保存迁移结果。检查未知值不覆盖原文件（R02–R04）。
- [x] 1.3 移除 Windows 的专用依赖、网络路径和配置控件，直接打开 Google 日历。复验共享样例、Google 请求和桌面编译（R01）。
- [ ] 1.4 在 Windows 交互桌面验证首次连接、多选、取消、断开和旧版 DPAPI 凭据清理。两端真实 Google 账号授权按客户端配置任务单独验收。

## 2. 文档与验收记录

- [x] 2.1 调整使用指南、开发文档、安装说明、未归档规格及 Google 客户端配置计划，核对共享样例与引用。

## 验证记录

- Mac 在临时副本运行 `xcodebuild -project apps/macos/Ytiv.xcodeproj -scheme Ytiv -destination 'platform=macOS,arch=arm64' test`。`testRetiredSourcesPauseWithoutLosingGoogleOrApple` 初次仍有四种来源，旧选择未暂停且清理队列为空。修改后原用例通过。使用隔离标识和合成数据执行 `-scheme YtivUI -only-testing:YtivUITests/ProfileWindowTests/testCloudSetupDoesNotChangeSourceOnCancel` 通过。
- Windows 在 Mac 上用临时 net10.0 测试项目链接 SettingsStore、日历模型、Google 读取与授权源码及对应测试，使用 `dotnet test portable`。`OnlyGoogleSurvivesUpgrade` 首次三组均保留三条连接。增加首次读取后的文件断言时，旧数据库字段仍存在。补上校验后保存，三组均通过。完整桌面测试需在 Windows 上执行。
- 最终回归中，Mac 单元测试 122 项通过，2 项真实日历测试跳过。隔离的来源选择、Apple 权限、模式日历多选界面测试 3 项通过。Windows 在临时项目运行 Google 接入和配置迁移测试 14 项通过，覆盖未知编号拒绝覆盖原文件。`dotnet build Ytiv.slnx -p:EnableWindowsTargeting=true` 零警告、零错误。`dotnet test tests/Ytiv.Core.Tests --no-build` 通过 32 项，`dotnet test tests/Ytiv.RuntimeSetup.Tests --no-build` 通过 24 项。依赖清单中已无 Microsoft 身份库。
