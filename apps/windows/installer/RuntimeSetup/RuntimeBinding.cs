using System;
using System.Diagnostics;
using System.IO;
using System.Linq;

namespace Ytiv.RuntimeSetup;

internal static class RuntimeBinding
{
    private const string Name = ".ytiv-runtime";

    // The SDK's apphost can search relative to the EXE before it starts managed code.
    // Only move or unlink the junction itself. Never enumerate or delete its contents.
    internal static int Apply(string folder, string? runtime, Func<int> activate)
    {
        var directory = new DirectoryInfo(folder);
        if (!directory.Exists || directory.Attributes.HasFlag(FileAttributes.ReparsePoint)) return 1;
        var link = Path.Combine(folder, Name);
        var previous = directory.GetFileSystemInfos(Name).SingleOrDefault();
        var backup = link + "-" + Guid.NewGuid().ToString("N");
        if (previous != null)
        {
            if (previous is not DirectoryInfo || !previous.Attributes.HasFlag(FileAttributes.ReparsePoint))
                return 1;
            Directory.Move(link, backup);
        }
        bool committed = false;
        try
        {
            if (runtime != null) CreateLink(folder, runtime);
            var code = activate();
            committed = code == 0;
            return code;
        }
        finally
        {
            if (committed)
            {
                if (previous != null) Directory.Delete(backup);
            }
            else
            {
                if (directory.GetFileSystemInfos(Name).SingleOrDefault() is DirectoryInfo current &&
                    current.Attributes.HasFlag(FileAttributes.ReparsePoint)) Directory.Delete(link);
                if (previous != null) Directory.Move(backup, link);
            }
        }
    }

    private static void CreateLink(string folder, string runtime)
    {
        var shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        const string command = "-NoProfile -NonInteractive -Command \"New-Item -ItemType Junction " +
            "-Path .ytiv-runtime -Target $env:YTIV_RUNTIME -ErrorAction Stop | Out-Null\"";
        var start = new ProcessStartInfo(shell, command)
            { UseShellExecute = false, WorkingDirectory = folder, CreateNoWindow = true };
        start.EnvironmentVariables["YTIV_RUNTIME"] = runtime;
        using var process = Process.Start(start) ?? throw new IOException();
        if (!process.WaitForExit(30000))
        {
            process.Kill();
            throw new TimeoutException();
        }
        if (process.ExitCode != 0 || !File.Exists(Path.Combine(folder, Name, "dotnet.exe")))
            throw new IOException();
    }
}
