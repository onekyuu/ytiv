using System;
using System.ComponentModel;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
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
                if (result == Outcome.Ready)
                    return system.Activate(args);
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

    private string? runtimeRoot;
    private bool needsLink;

    private int Activate(string[] args)
    {
        var app = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Programs", "Ytiv");
        var here = AppDomain.CurrentDomain.BaseDirectory;
        if (args.SequenceEqual(["--bind", "--silent"]))
            return RuntimeBinding.Apply(Environment.CurrentDirectory, needsLink ? runtimeRoot : null, () => 0);
        if (args.SequenceEqual(["--deploy", "--silent"]) &&
            string.Equals(Environment.CurrentDirectory, app, StringComparison.OrdinalIgnoreCase))
            return RuntimeBinding.Apply(app, needsLink ? runtimeRoot : null,
                () => RunDesktop(Path.Combine(here, "payload"), "--deploy \"" + app + "\""));
        if (args.Length == 3 && args[0] == "--cleanup" && args[1] is "keep" or "delete" && args[2] == "--silent")
            return RuntimeBinding.Apply(here, null, () => RunDesktop(here, "--cleanup " + args[1]));
        return args.All(arg => arg is "--silent" or "--uninstall") ? 0 : 1;
    }

    private int RunDesktop(string folder, string arguments)
    {
        var start = new ProcessStartInfo(Path.Combine(folder, "Ytiv.Desktop.exe"), arguments)
            { UseShellExecute = false, WorkingDirectory = folder, CreateNoWindow = true };
        // The temporary installer payload has no app-relative link.
        start.EnvironmentVariables["DOTNET_ROOT_X64"] = runtimeRoot!;
        using var process = Process.Start(start) ?? throw new Win32Exception();
        process.WaitForExit();
        return process.ExitCode;
    }

    private static IEnumerable<(string Root, bool NeedsLink)> Roots()
    {
        using var hive = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry32);
        using var key = hive.OpenSubKey(@"SOFTWARE\dotnet\Setup\InstalledVersions\x64");
        var registered = key?.GetValue("InstallLocation") as string;
        var standard = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "dotnet");
        if (string.IsNullOrWhiteSpace(registered))
            yield return (standard, false);
        else
        {
            yield return (registered!, false);
            // A stale registered root can mask an otherwise usable Program Files installation.
            if (!string.Equals(registered, standard, StringComparison.OrdinalIgnoreCase))
                yield return (standard, true);
        }

        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        yield return (Path.Combine(local, "Programs", "dotnet"), true);
        yield return (Path.Combine(local, "Microsoft", "dotnet"), true);
        yield return (Path.Combine(local, "dotnet"), true);
        yield return (Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".dotnet"), true);
    }

    public string[] InstalledX64()
    {
        runtimeRoot = null;
        foreach (var (root, bind) in Roots())
        {
            try
            {
                var host = Path.Combine(root, "dotnet.exe");
                if (!File.Exists(host) || !IsX64(host)) continue;
                var lines = Capture(host, "--list-runtimes")
                    .Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries);
                if (!RuntimeGuide.Compatible(lines)) continue;
                runtimeRoot = root;
                needsLink = bind;
                return lines;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or Win32Exception
                or TimeoutException or ArgumentException or NotSupportedException) { }
        }
        return [];
    }

    private static bool IsX64(string file)
    {
        using var reader = new BinaryReader(File.OpenRead(file));
        if (reader.ReadUInt16() != 0x5a4d) return false;
        reader.BaseStream.Position = 0x3c;
        reader.BaseStream.Position = reader.ReadUInt32();
        return reader.ReadUInt32() == 0x4550 && reader.ReadUInt16() == 0x8664;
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
