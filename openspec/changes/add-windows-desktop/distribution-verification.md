# 第 7 组验证记录

在仓库根目录构建安装包。测试在 `apps/windows` 运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter 方法名 --logger "console;verbosity=normal"` 后去掉过滤条件回归。只使用隔离配置和模拟注册表，不安装到开发账号。

## 7.1 · 通过

根目录运行 `./apps/windows/installer/build.ps1`。Inno Setup 6.7.3 首次拒绝压缩参数，改为 zip/1 后生成 0.3.0-beta.1 当前用户安装包与 SHA256 文件。两个单文件发布均为 x64，按清单只收桌面、宿主和扩展产物，扩展测试 10/10。三份 EXE 均未签名。最终包于全组完成后重建。

## 7.2 · 通过

SkipAndReopenGuideWithoutChrome 首次找不到引导。设置 `YTIV_INTERACTIVE_TESTS=1`，运行 `dotnet test tests/Ytiv.Interactive.Tests --no-restore --filter SkipAndReopenGuideWithoutChrome`，随后全量 27/27。跳过只保存引导偏好，直接编辑模式，不启动浏览器或授权，可从通用设置再打开。

## 7.3 · 通过

RegisterBothViewsAndRepairMissingFile 首次两种视图均无值。验证宿主绝对路径、唯一扩展来源与稳定导出目录，删除 worker.js 后重建服务并修复。离线 75/75，含 6.8 的管道回放。

## 7.4 · 通过

PreserveUnknownRegistrationChangesAndOptOut 首次未知注册被改写。按持久路径及 SHA256 核对受管文件，保留被修改的文件和其他注册。显式移除记录停用，重启不写入，手动启用可恢复。离线 76/76。

## 7.5 · 通过

LockedOrIncompleteUpgradeLeavesOldReleaseRunnable 首次未拒绝占用。排他预检、同卷暂存及逐文件校验后切换，模拟宿主被锁和后续文件路径发生冲突，确认旧文件保留，正常覆盖保留配置。离线 77/77。Inno 调用同一部署入口，旧版本实际启动及取消安装留给 7.7。

## 7.6 · 通过

CleanupRemovesOnlyOwnedData 首次保留和删除分支均有残留注册。按已保存连接及待清理 ID 移除凭据，验证其他凭据和非自有启动命令保留，个人模式按选择处理。离线 79/79。卸载界面提示各配置手动移除扩展。

补测 UninstallCleansCredentialsEvenWithDamagedPrimary。主配置损坏时首次发现已知凭据残留。现在另从有效备份识别受管 ID，清理登录项和受管集成后报告损坏，原配置保留供显式恢复。离线 80/80。

## 7.7 · 待验收

更新根 README、开发与安装说明。按说明重新编译 0.3.0-beta.1，检查两份自包含 EXE、扩展、未签名状态和安装器校验文件。当前为开发账号，无干净的标准测试用户，未执行真实安装、升级、回退、卸载和重装。
