# 第 5 组验证记录

在 `apps/windows` 运行 `dotnet test tests/Ytiv.Offline.Tests --no-restore --filter 方法名 --logger "console;verbosity=normal"` 确认首次失败，去掉过滤条件运行回归。交互用例设置进程级 `YTIV_INTERACTIVE_TESTS=1` 并替换为 `tests/Ytiv.Interactive.Tests`，仅操作专用窗口。

## 5.1 · 通过

SameExecutableAcrossListBrowseAndWindow 首次列表为空。AppsFolder、开始菜单、浏览和窗口解析共用规范绝对路径，大小写及点段等价，不同盘符同名程序独立。离线 62/62，原生窗口联动见 5.6，完整设备验收见 8.3。

## 5.2 · 通过

PackageIdentitySurvivesUpgradeAndSkipsSharedHost 首次得到带版本目录的 EXE，改用已确认的 AUMID，无法区分的宿主跳过。MissingPathRequestsReselection 首次无重选提示，现显示缺失路径。离线 63/63，交互 1/1。真实打包应用升级留给 8.3。

## 5.3 · 通过

StartSwitchExpiryAndExit 首次专注开始没有发起切离。回放 focus-timelines.json 的 overlap，用可控时钟检查切换、放行到期、模式接替及退出取消订阅。离线 64/64。系统通知由 WPF 消息线程排队，测试替换外部窗口边界。

## 5.4 · 通过

RejectStaleDestroyedAndReusedWindows 首次空句柄也产生操作。复核前台、进程创建时间、身份、专注与许可，重复通知合并。空句柄、销毁和复用都无操作，离开再返回可重新判断。离线 65/65。

## 5.5 · 通过

EssentialWindowsStayAvailable 首次自身窗口被操作。按本进程、系统目录与窗口类识别豁免，覆盖解锁、输入法、认证和外壳，普通目录同名 EXE 仍受规则约束。离线 66/66。

## 5.6 · 通过

BlockedNoticeAllowsOnlyOriginalWindowAfterGrant 首次没有提示目标，NativeMinimizeAndRestoreKeepDraft 首次最小化确认失败。使用专用 EditorWindow 读取真实窗口身份、异步最小化并恢复，进程仍在，未保存文本保留。隔离回放验证放行前与句柄被复用时拒绝恢复。离线 67/67，交互 1/1。

## 5.7 · 通过

CoverageFailureDoesNotRetryEveryTick 首次无提示。读取失败与最小化失败显示覆盖不足，重复时钟不再操作，退出专注清除提示。离线 68/68，交互全量 26/26。可控范围为专用编辑器窗口，权限拒绝和共享宿主只做隔离回放，详见桌面说明。
