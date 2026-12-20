# Windows 安装、更新与移除

第四阶段起仅提供 Windows 11 x64 精简版。桌面程序和 Chrome 本机宿主共用系统的 .NET 运行时。Chrome 扩展随包提供。安装器和两个程序均按未签名内测版分发。请核实文件来源和 SHA256，遇到系统拦截时不要关闭安全保护。

## 安装前准备

从[微软 .NET 10 下载页](https://dotnet.microsoft.com/zh-cn/download/dotnet/10.0)选择 **.NET Desktop Runtime 10.0 → Windows → x64** 的最新正式补丁。已具备该运行时的电脑无需重复安装。仅装普通 .NET Runtime、ASP.NET Core Runtime、x86 版本或其他主版本都不满足要求。安装微软运行时可能需要管理员权限，Ytiv 本身仍按当前用户安装。

可在 PowerShell 中检查系统默认安装位置。预期同时列出 `Microsoft.NETCore.App 10.0.x` 和 `Microsoft.WindowsDesktop.App 10.0.x`。详见[微软运行时检测说明](https://learn.microsoft.com/zh-cn/dotnet/core/install/how-to-detect-installed-versions)。

```powershell
& "$env:ProgramW6432\dotnet\dotnet.exe" --list-runtimes
```

从旧的自包含版本升级也需要先安装运行时。安装器会在写入前检查，缺少时提示打开微软页面。完成依赖安装后重新运行安装器。卸载时客户端还需要运行以清理凭据和注册，请先卸载 Ytiv 再考虑移除 .NET。其他程序也可能依赖它，Ytiv 不会自行移除共享运行时。

## 从源码打包

先按[开发说明](windows-development.md)准备 .NET、Node 24 和 npm 依赖。使用 Inno Setup 6.7.3。仓库根目录执行以下 PowerShell 命令。

```powershell
npm.cmd --prefix extensions/chrome ci
./apps/windows/installer/build.ps1
Get-FileHash -Algorithm SHA256 ./apps/windows/bin/installer/Ytiv-0.3.0-beta.1-win-x64.exe
Get-Content ./apps/windows/bin/installer/Ytiv-0.3.0-beta.1-win-x64.exe.sha256
```

## 安装与首次使用

1. 在干净的普通测试账号运行安装器，程序安装到 `%LOCALAPPDATA%\Programs\Ytiv`。从开始菜单打开 Ytiv。可跳过引导直接建模式，稍后从通用设置重新打开。默认不开启登录启动或日历联动。
2. 根据[桌面入门](windows-desktop.md)连接日历。Google 和 Microsoft 需另配桌面客户端，包内不含开发凭据。未安装 Chrome 仍可配置应用。
3. 网站限制需在「Chrome」页选择「启用或修复集成」。核对当前用户两种视图的 `Software\Google\Chrome\NativeMessagingHosts\local.ytiv.windows`，默认值指向本机宿主清单。每个 Chrome 配置在 `chrome://extensions` 开启开发者模式，加载 `%LOCALAPPDATA%\Ytiv\ChromeExtension`。确认 ID 为 `kkjebfhpdhgdkgkfkbekpjmmgdfheonn`，并在弹窗检查实际同步。无痕需另行授权。
4. 缺文件时用同一按钮修复。存在其他注册或被修改的文件时先核实来源并备份，解决冲突后再试。移除集成后只有手动启用才会恢复。

## 升级、回退与卸载

- 升级前保留上一版安装包及校验值，备份个人模式。退出托盘和正在使用宿主的 Chrome 配置后运行新版。检查模式、连接和启动偏好，再手动修复并重新加载已启用的扩展。
- 验收占用场景时保留测试宿主运行，遇到占用提示后取消，确认原版仍可打开。切换失败时检查上一版文件和注册，确认无文件占用后再试。需要回退时退出应用并运行已验证、配置格式兼容的旧安装包。
- 从系统「已安装的应用」卸载。先退出 Ytiv 和宿主，确认是否保留个人模式。移除受管注册、登录项及连接凭据后，还需逐个 Chrome 配置手动移除扩展。重装后核对模式保留选择并重新授权日历。
- 第四阶段已验证两个精简 EXE 和扩展资源。新安装器的 Windows 实机安装、升级、卸载与重装仍待验收，见[精简版验证](../openspec/changes/reduce-windows-installer-size/tasks.md)。
