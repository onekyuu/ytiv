using Ytiv.Desktop;

namespace Ytiv.Offline.Tests;

public class StartupTests
{

    [Fact]
    public void SecondLaunchSignalsPrimaryAndExitAllowsRestart()
    {
        var name = "Ytiv.Tests." + Guid.NewGuid().ToString("N");
        using var activated = new AutoResetEvent(false);
        using (var primary = new SingleInstance(name, () => activated.Set()))
        {
            Assert.True(primary.IsPrimary);
            using var second = new SingleInstance(name, () => { });
            Assert.False(second.IsPrimary);
            Assert.True(activated.WaitOne(TimeSpan.FromSeconds(3)));
            Assert.False(activated.WaitOne(0));
        }
        using var restarted = new SingleInstance(name, () => { });
        Assert.True(restarted.IsPrimary);
    }

    private sealed class Entry : IRunEntry
    {
        public string? Command { get; set; }
        public bool DisabledBySystem { get; set; }
        public bool Denied { get; set; }
        public string? Read() => Command;
        public void Write(string? command)
        {
            if (Denied)
                throw new UnauthorizedAccessException();
            Command = command;
        }
    }

    [Fact]
    public void LoginIsOptInAndQuotesSpacedPath()
    {
        var entry = new Entry();
        var startup = new LoginStartup(entry, @"C:\Test Apps\Ytiv.exe");
        Assert.False(startup.Enabled);
        Assert.True(startup.SetEnabled(true));
        Assert.Equal("\"C:\\Test Apps\\Ytiv.exe\" --background", entry.Command);
        Assert.True(startup.Enabled);
        Assert.True(startup.SetEnabled(false));
        Assert.Null(entry.Command);
    }

    [Fact]
    public void DeniedOrDisabledLoginDoesNotReportSuccess()
    {
        var entry = new Entry { Denied = true };
        var startup = new LoginStartup(entry, @"C:\Test Apps\Ytiv.exe");
        Assert.False(startup.SetEnabled(true));
        Assert.False(startup.Enabled);
        entry.Denied = false;
        entry.DisabledBySystem = true;
        Assert.False(startup.SetEnabled(true));
        Assert.False(startup.Enabled);
        Assert.Null(entry.Command);
    }

    [Fact]
    public void OversizedOrUnownedEntryIsNeverWritten()
    {
        var entry = new Entry();
        var tooLong = new LoginStartup(entry, @"C:\" + new string('a', 250) + ".exe");
        Assert.False(tooLong.SetEnabled(true));
        Assert.Null(entry.Command);
        entry.Command = "other";
        var startup = new LoginStartup(entry, @"C:\Ytiv.exe");
        Assert.False(startup.SetEnabled(true));
        Assert.False(startup.SetEnabled(false));
        Assert.Equal("other", entry.Command);
    }
}
