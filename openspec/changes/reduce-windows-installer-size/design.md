# Design

## Context

原版两个程序均使用自包含单文件发布。Chrome 扩展仅包含网页和脚本，无需 .NET。宿主须保留控制台标准输入输出，不能合并到图形入口。

## Decisions

两个入口均使用 win-x64、框架依赖、单文件发布。桌面依赖 Microsoft.WindowsDesktop.App，宿主依赖 Microsoft.NETCore.App。微软的 Desktop Runtime 同时提供两者。保留中文资源及默认资源，不裁剪 WPF。Inno Setup 6.7.3 采用 LZMA2 整体压缩。

### 安装与升级

[Ytiv.iss](../../../apps/windows/installer/Ytiv.iss) 使用基于 Windows 11 内置 .NET Framework 4.8 的独立引导程序。安装时从临时目录运行，卸载时以只读模式调用已安装的副本。安装与升级在写入 Ytiv 文件前完成下列步骤。

1. 检查稳定版 Microsoft.WindowsDesktop.App 和 Microsoft.NETCore.App 10.0.x。满足条件直接继续，不联网。缺失时提供「下载并安装」「手动安装后重新检测」「取消」，说明来源、下载量及可能出现的系统权限提示。静默模式缺少依赖时以失败退出，不弹窗、不下载。
2. 只在明确同意后从微软官方 HTTPS 来源下载已选定的稳定版 Windows x64 桌面运行时到独立临时目录。构建时固定版本、地址、大小和官方 SHA-512，随安装器发布这些元数据，记录更新方法。校验内容摘要和微软发布者的有效 Authenticode 签名，任一失败均不执行。只允许微软运行时安装程序按需申请提升。
3. 等待安装程序退出，区分成功、取消、失败和要求重启。成功后重新检测，只有满足依赖才能继续原 Ytiv 安装。需要重启时提示用户重启后重跑，不主动重启。所有退出路径清理临时下载。失败时提供重试或[微软手动下载入口](https://dotnet.microsoft.com/zh-cn/download/dotnet/10.0)，不改动既有 Ytiv 文件、配置和注册。

### 卸载与验证

卸载依赖客户端清理凭据，仅检测并在缺失时提示手动修复，不触发自动安装，也不移除系统运行时。保留已有两个 EXE 文件名、开始菜单标识与 AppId。用本地合成响应、模拟安装结果和隔离目录测试分支，真实安装及系统提权仅在专用 Windows 测试环境验收。

## Risks / Trade-offs

首次使用需额外安装运行时。只装 ASP.NET Core、普通 .NET Runtime、其他主版本或 x86 版不满足要求。Mac 上检查发布内容与压缩样本，最终安装器大小和实际安装流程在 Windows 上验收。
