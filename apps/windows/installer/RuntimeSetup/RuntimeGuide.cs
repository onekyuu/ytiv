using System;
using System.IO;
using System.ComponentModel;
using System.Net.Http;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace Ytiv.RuntimeSetup;

public enum Choice { Cancel, Download, Manual }
public enum Outcome { Ready, Missing, Cancelled, Failed, Restart }

public interface IRuntimeEnvironment
{
    string[] InstalledX64();
    Choice Ask();
    void ManualInstall();
    string? ValidSigner(string path);
    int Install(string path);
}

public sealed class RuntimeGuide(IRuntimeEnvironment system, HttpMessageHandler? handler = null,
    int size = RuntimeGuide.InstallerSize, string digest = RuntimeGuide.Sha512)
{
    public const string Version = "10.0.16";
    public const int InstallerSize = 60025416;
    public const string Sha512 = "1e4789b5cae57483bf4f2f1e8fe7580e0fec466fb440eefd39230765b2eed77f32bcbe661ca3bc68450446ffb082798c3e628a0388f53096a738a464bf13d58d";
    private const string Url = "https://builds.dotnet.microsoft.com/dotnet/WindowsDesktop/" +
        Version + "/windowsdesktop-runtime-" + Version + "-win-x64.exe";

    internal static bool Compatible(string[] lines)
    {
        // --list-runtimes reports a separate shared\<framework> directory for each entry.
        var entries = lines.Select(line => Regex.Match(line,
            @"^Microsoft\.(NETCore|WindowsDesktop)\.App 10\.0\.[0-9]+ \[(.+)\]$"))
            .Where(match => match.Success);
        return entries.GroupBy(match => Regex.Replace(match.Groups[2].Value,
                @"[\\/]Microsoft\.(NETCore|WindowsDesktop)\.App$", ""), StringComparer.OrdinalIgnoreCase)
            .Any(group => group.Select(match => match.Groups[1].Value).Distinct().Count() == 2);
    }

    private bool Ready() => Compatible(system.InstalledX64());

    public Outcome Ensure(bool silent, bool uninstall = false)
    {
        if (Ready()) return Outcome.Ready;
        if (silent || uninstall) return Outcome.Missing;
        var choice = system.Ask();
        if (choice == Choice.Cancel) return Outcome.Cancelled;
        if (choice == Choice.Manual)
        {
            system.ManualInstall();
            return Ready() ? Outcome.Ready : Outcome.Missing;
        }
        if (choice != Choice.Download) return Outcome.Failed;
        return FetchAndInstall();
    }

    private Outcome FetchAndInstall()
    {
        try
        {
            using var client = new HttpClient(handler ?? new HttpClientHandler { AllowAutoRedirect = false },
                disposeHandler: handler == null)
            {
                MaxResponseContentBufferSize = size,
                Timeout = TimeSpan.FromMinutes(5)
            };
            using var reply = client.GetAsync(Url).GetAwaiter().GetResult();
            if (reply.StatusCode != HttpStatusCode.OK) return Outcome.Failed;
            var data = reply.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult();
            if (data.Length != size) return Outcome.Failed;
            return VerifyAndInstall(data);
        }
        catch (Win32Exception e)
        {
            return e.NativeErrorCode == 1223 ? Outcome.Cancelled : Outcome.Failed;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or HttpRequestException
            or OperationCanceledException or CryptographicException)
        {
            return Outcome.Failed;
        }
    }

    private Outcome VerifyAndInstall(byte[] data)
    {
        var folder = Path.Combine(Path.GetTempPath(), "Ytiv-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        var path = Path.Combine(folder, "windowsdesktop-runtime.exe");
        try
        {
            using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                output.Write(data, 0, data.Length);

            // Keep the checked file open without write or delete sharing through process exit.
            using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            using var sha = SHA512.Create();
            var actual = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "");
            if (!string.Equals(actual, digest, StringComparison.OrdinalIgnoreCase) ||
                !Regex.IsMatch(system.ValidSigner(path) ?? "", @"(?:^|,\s*)O=Microsoft Corporation(?:,|$)")) return Outcome.Failed;
            return system.Install(path) switch
            {
                0 => Ready() ? Outcome.Ready : Outcome.Missing,
                1223 or 1602 => Outcome.Cancelled,
                1641 or 3010 => Outcome.Restart,
                _ => Outcome.Failed
            };
        }
        finally
        {
            File.Delete(path);
            Directory.Delete(folder);
        }
    }
}
