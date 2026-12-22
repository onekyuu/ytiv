using System.Diagnostics;
using System.IO;
using Microsoft.Win32;
using Ytiv.Desktop.Applications;

namespace Ytiv.Desktop.Browser;

internal sealed class ChromeProcesses(string processName, string installation)
{
    private readonly HashSet<string> Installed = Locations(processName, installation).Select(path => AppCatalog.Identify(path))
        .OfType<string>().ToHashSet();

    private static IEnumerable<string> Locations(string processName, string installation)
    {
        foreach (var root in new[] { Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86,
            Environment.SpecialFolder.LocalApplicationData })
            yield return Path.Combine(Environment.GetFolderPath(root), installation, "Application", processName + ".exe");
        foreach (var hive in new[] { Registry.CurrentUser, Registry.LocalMachine })
        {
            string? path;
            try
            {
                using var key = hive.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\App Paths\" + processName + ".exe");
                path = (key?.GetValue("") as string)?.Trim('"');
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or
                System.Security.SecurityException) { continue; }
            if (path != null && File.Exists(path)) yield return path;
        }
    }

    internal IEnumerable<string> Running()
    {
        using var current = Process.GetCurrentProcess();
        foreach (var process in Process.GetProcessesByName(processName))
        {
            using (process)
            {
                string? path;
                try { path = process.SessionId == current.SessionId && process.MainWindowHandle != IntPtr.Zero ? process.MainModule?.FileName : null; }
                catch (Exception error) when (error is InvalidOperationException or System.ComponentModel.Win32Exception
                    or NotSupportedException) { continue; }
                if (path != null && AppCatalog.Identify(path) is { } id && Installed.Contains(id)) yield return id;
            }
        }
    }
}
