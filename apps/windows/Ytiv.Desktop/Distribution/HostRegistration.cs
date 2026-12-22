using System.IO;
using Microsoft.Win32;

namespace Ytiv.Desktop.Distribution;

public interface IHostRegistration
{
    string? Read(bool x64);
    void Write(bool x64, string? value);
}

internal sealed class HostRegistration(bool edge = false) : IHostRegistration
{
    private readonly string Key = edge
        ? @"Software\Microsoft\Edge\NativeMessagingHosts\" + ChromeIntegration.EdgeHostName
        : @"Software\Google\Chrome\NativeMessagingHosts\" + ChromeIntegration.HostName;

    private static RegistryKey Open(bool x64) =>
        RegistryKey.OpenBaseKey(RegistryHive.CurrentUser, x64 ? RegistryView.Registry64 : RegistryView.Registry32);

    public string? Read(bool x64)
    {
        using var root = Open(x64);
        using var key = root.OpenSubKey(Key);
        return key?.GetValue("", null, RegistryValueOptions.DoNotExpandEnvironmentNames) switch
        {
            null => null,
            string value => value,
            _ => throw new IOException(Key)
        };
    }

    public void Write(bool x64, string? value)
    {
        using var root = Open(x64);
        using var key = root.CreateSubKey(Key);
        if (value == null) key.DeleteValue("", false);
        else key.SetValue("", value);
    }
}
