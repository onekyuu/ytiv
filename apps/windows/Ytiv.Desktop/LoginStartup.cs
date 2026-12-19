using System.IO;
using Microsoft.Win32;

namespace Ytiv.Desktop;

public interface IRunEntry
{
    string? Read();
    void Write(string? command);
    bool DisabledBySystem { get; }
}

public sealed class LoginStartup(IRunEntry entry, string executable)
{
    private readonly string command = $"\"{executable}\" --background";
    public bool Enabled
    {
        get
        {
            try { return entry.Read() == command && !entry.DisabledBySystem; }
            catch (Exception ex) when (IsRegistryError(ex)) { return false; }
        }
    }

    private static bool IsRegistryError(Exception error) =>
        error is UnauthorizedAccessException or IOException or System.Security.SecurityException;

    public bool SetEnabled(bool enabled)
    {
        try
        {
            var existing = entry.Read();
            if (existing != null && existing != command)
                return false;
            if (enabled && (command.Length > 260 || !Path.IsPathFullyQualified(executable) || entry.DisabledBySystem))
                return false;
            entry.Write(enabled ? command : null);
            return enabled ? entry.Read() == command && !entry.DisabledBySystem : entry.Read() == null;
        }
        catch (Exception ex) when (IsRegistryError(ex))
        {
            return false;
        }
    }
}

internal sealed class CurrentUserRunEntry : IRunEntry
{
    private const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string Approval = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
    private const string Name = "Ytiv";

    public string? Read()
    {
        using var key = Registry.CurrentUser.OpenSubKey(Run);
        return key?.GetValue(Name, null, RegistryValueOptions.DoNotExpandEnvironmentNames) switch
        {
            null => null,
            string value => value,
            _ => throw new IOException()
        };
    }

    public bool DisabledBySystem
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(Approval);
            // 只读，未识别的审批状态不宣称已启用。
            return key?.GetValue(Name) switch
            {
                null => false,
                byte[] { Length: > 0 } data => data[0] is not (2 or 6),
                _ => true
            };
        }
    }

    public void Write(string? command)
    {
        using var key = Registry.CurrentUser.CreateSubKey(Run);
        if (command == null)
            key.DeleteValue(Name, throwOnMissingValue: false);
        else
            key.SetValue(Name, command, RegistryValueKind.String);
    }
}
