using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Ytiv.RuntimeSetup;

// This bootstrapper targets the .NET Framework supplied with Windows 11.
internal sealed class Program : IRuntimeEnvironment
{
    private const string Title = "Ytiv · 安装前检查";

    [STAThread]
    private static int Main(string[] args)
    {
        bool silent = Array.IndexOf(args, "--silent") >= 0;
        bool uninstall = Array.IndexOf(args, "--uninstall") >= 0;
        try
        {
            Application.EnableVisualStyles();
            var system = new Program();
            var guide = new RuntimeGuide(system);
            while (true)
            {
                var result = guide.Ensure(silent, uninstall);
                if (result == Outcome.Ready) return 0;
                if (silent || uninstall || result == Outcome.Cancelled) return 1;
                if (result == Outcome.Restart)
                {
                    MessageBox.Show("微软安装程序要求重启。请重启后重新运行 Ytiv 安装器。", Title);
                    return 3010;
                }
                var reason = result == Outcome.Missing ? "仍未检测到所需的桌面运行时。"
                    : "下载、文件验证或安装失败。请检查网络和系统权限。";
                if (MessageBox.Show(reason + "重试时也可以选择手动安装。", Title,
                    MessageBoxButtons.RetryCancel, MessageBoxIcon.Warning) != DialogResult.Retry) return 1;
            }
        }
        catch (Exception)
        {
            if (!silent) MessageBox.Show("无法检查或安装运行时，请手动安装 .NET 10 桌面运行时 x64 后重试。", Title);
            return 1;
        }
    }

    public string[] InstalledX64()
    {
        using var hive = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32);
        using var key = hive.OpenSubKey(@"SOFTWARE\dotnet\Setup\InstalledVersions\x64");
        var root = key?.GetValue("InstallLocation") as string ??
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "dotnet");
        var host = Path.Combine(root, "dotnet.exe");
        if (!File.Exists(host)) return [];
        var lines = Capture(host, "--list-runtimes");
        return lines.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries);
    }

    public Choice Ask()
    {
        var prompt = $"需要 .NET 10 桌面运行时 x64。是否从微软下载并安装 {RuntimeGuide.Version} " +
            $"（约 {RuntimeGuide.InstallerSize / 1048576.0:F1} MiB）？安装时可能需要管理员批准。\n\n" +
            "是 · 下载、验证并安装\n否 · 打开微软官网，手动安装后重新检测\n取消 · 退出引导";
        return MessageBox.Show(prompt, Title, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question,
            MessageBoxDefaultButton.Button3) switch
        {
            DialogResult.Yes => Choice.Download,
            DialogResult.No => Choice.Manual,
            _ => Choice.Cancel
        };
    }

    public void ManualInstall()
    {
        Process.Start(new ProcessStartInfo("https://dotnet.microsoft.com/zh-cn/download/dotnet/10.0")
            { UseShellExecute = true })?.Dispose();
        MessageBox.Show("请安装 .NET Desktop Runtime 10.0（Windows x64 正式版），完成后点确定重新检测。", Title);
    }

    public string? ValidSigner(string path)
    {
        var shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        // Keep the filename out of the command text. Get-AuthenticodeSignature validates the trust chain.
        const string command = "-NoProfile -NonInteractive -Command \"$s = Get-AuthenticodeSignature " +
            "-LiteralPath $env:YTIV_INSTALL_FILE; if ($s.Status -ne 'Valid') { exit 1 }; " +
            "$s.SignerCertificate.Subject\"";
        return Capture(shell, command, path).Trim();
    }

    private static string Capture(string file, string arguments, string? input = null)
    {
        var start = new ProcessStartInfo(file, arguments)
        {
            UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true
        };
        if (input != null) start.EnvironmentVariables["YTIV_INSTALL_FILE"] = input;
        using var process = Process.Start(start) ?? throw new Win32Exception();
        var output = process.StandardOutput.ReadToEndAsync();
        if (!process.WaitForExit(60000))
        {
            process.Kill();
            throw new TimeoutException();
        }
        return process.ExitCode == 0 ? output.GetAwaiter().GetResult() : "";
    }

    public int Install(string path)
    {
        using var installer = Process.Start(new ProcessStartInfo(path, "/install /passive /norestart")
        {
            UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(path)
        }) ?? throw new Win32Exception();
        installer.WaitForExit();
        return installer.ExitCode;
    }
}
