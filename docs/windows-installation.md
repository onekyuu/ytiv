# Windows 安装、更新与移除

面向 Windows 11 x64 标准用户。[内测版 0.3.0-beta.2](https://github.com/onekyuu/ytiv/releases/tag/v0.3.0-beta.2) 含 .NET 10 运行时、桌面端、Native Messaging 宿主与扩展。安装器和两个应用程序均未签名。请核实文件来源，比较独立取得的 SHA256 校验值。系统策略阻止安装时请停止，不要关闭安全保护。

## 从源码打包

先按[开发说明](windows-development.md)准备 .NET、Node 24 和 npm 依赖。使用 Inno Setup 6，验证版本为 6.7.3。仓库根目录执行以下 PowerShell 命令。

```powershell
npm.cmd --prefix extensions/chrome ci
./apps/windows/installer/build.ps1
Get-FileHash -Algorithm SHA256 ./apps/windows/bin/installer/Ytiv-0.3.0-beta.2-win-x64.exe
Get-Content ./apps/windows/bin/installer/Ytiv-0.3.0-beta.2-win-x64.exe.sha256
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
- 本机已验证构建及隔离的升级与清理逻辑。干净标准用户上的实际安装、升级、卸载与重装仍待验收，见[分发验证](../openspec/changes/add-windows-desktop/distribution-verification.md)。
