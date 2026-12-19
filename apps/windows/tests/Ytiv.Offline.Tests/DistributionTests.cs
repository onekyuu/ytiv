using System.Text.Json;
using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;
using Ytiv.Desktop.Distribution;

namespace Ytiv.Offline.Tests;

public class DistributionTests
{
    private sealed class Registration : IHostRegistration
    {
        public string? X86;
        public string? X64;
        public string? Read(bool x64) => x64 ? X64 : X86;
        public void Write(bool x64, string? value)
        {
            if (x64) X64 = value;
            else X86 = value;
        }
    }

    private static string InstallRoot(OfflineEnvironment env)
    {
        var root = Directory.CreateDirectory(Path.Combine(env.Config.FullName, "program files")).FullName;
        File.WriteAllText(Path.Combine(root, "Ytiv.Host.exe"), "host");
        File.WriteAllText(Path.Combine(root, "Ytiv.Desktop.exe"), "desktop");
        var assets = Directory.CreateDirectory(Path.Combine(root, "Chrome")).FullName;
        File.WriteAllText(Path.Combine(assets, "manifest.json"), """{"version":"0.2.0"}""");
        File.WriteAllText(Path.Combine(assets, "worker.js"), "worker");
        return root;
    }

    [Fact]
    public void RegisterBothViewsAndRepairMissingFile()
    {
        using var env = new OfflineEnvironment();
        var registry = new Registration();
        var root = InstallRoot(env);
        var chrome = new ChromeIntegration(root, env.Config.FullName, registry);
        chrome.Enable();
        Assert.NotNull(registry.X86);
        Assert.Equal(registry.X86, registry.X64);
        var manifest = JsonSerializer.Deserialize<JsonElement>(File.ReadAllBytes(registry.X86));
        Assert.Equal("local.ytiv.windows", manifest.GetProperty("name").GetString());
        Assert.Equal(Path.Combine(root, "Ytiv.Host.exe"), manifest.GetProperty("path").GetString());
        Assert.Equal("chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/",
            Assert.Single(manifest.GetProperty("allowed_origins").EnumerateArray()).GetString());
        var worker = Path.Combine(env.Config.FullName, "ChromeExtension", "worker.js");
        File.Delete(worker);
        new ChromeIntegration(root, env.Config.FullName, registry).Enable();
        Assert.Equal("worker", File.ReadAllText(worker));
    }

    [Fact]
    public void PreserveUnknownRegistrationChangesAndOptOut()
    {
        using var env = new OfflineEnvironment();
        var root = InstallRoot(env);
        var registry = new Registration { X64 = "other" };
        var chrome = new ChromeIntegration(root, env.Config.FullName, registry);
        Assert.Throws<IOException>(chrome.Enable);
        Assert.Equal("other", registry.X64);
        Assert.Null(registry.X86);
        registry.X64 = null;
        chrome.Enable();
        var worker = Path.Combine(chrome.Export, "worker.js");
        File.WriteAllText(worker, "changed");
        Assert.Throws<IOException>(chrome.Enable);
        Assert.Throws<IOException>(chrome.Remove);
        Assert.Equal("changed", File.ReadAllText(worker));
        Assert.Null(registry.X86);
        Assert.Null(registry.X64);
        File.Delete(worker);
        chrome.Remove();
        var restart = new ChromeIntegration(root, env.Config.FullName, registry);
        Assert.True(restart.Disabled);
        Assert.Null(registry.X64);
        restart.Enable();
        Assert.False(restart.Disabled);
        registry.X86 = "other";
        Assert.Throws<IOException>(restart.Remove);
        Assert.Equal("other", registry.X86);
        Assert.Null(registry.X64);
    }

    [Fact]
    public void LockedOrIncompleteUpgradeLeavesOldReleaseRunnable()
    {
        using var env = new OfflineEnvironment();
        var root = InstallRoot(env);
        using var next = new OfflineEnvironment();
        var payload = InstallRoot(next);
        var desktop = Path.Combine(root, "Ytiv.Desktop.exe");
        var host = Path.Combine(root, "Ytiv.Host.exe");
        File.WriteAllText(Path.Combine(payload, "Ytiv.Desktop.exe"), "next");
        File.WriteAllText(Path.Combine(payload, "Ytiv.Host.exe"), "next-host");
        var store = new Ytiv.Desktop.SettingsStore(env.Config.FullName);
        store.Save(new([new Ytiv.Core.FocusProfile("one", "学习")]));
        using (File.Open(host, FileMode.Open, FileAccess.Read, FileShare.Read))
            Assert.Throws<IOException>(() => ReleaseSwitch.Apply(payload, root));
        Assert.Equal("desktop", File.ReadAllText(desktop));
        var conflict = Path.Combine(root, "Chrome", "conflict.js");
        Directory.CreateDirectory(conflict);
        File.WriteAllText(Path.Combine(payload, "Chrome", "conflict.js"), "new");
        Assert.ThrowsAny<Exception>(() => ReleaseSwitch.Apply(payload, root));
        Assert.Equal("desktop", File.ReadAllText(desktop));
        Assert.Equal("host", File.ReadAllText(host));
        Directory.Delete(conflict);
        ReleaseSwitch.Apply(payload, root);
        Assert.Equal("next", File.ReadAllText(desktop));
        Assert.Equal("next-host", File.ReadAllText(host));
        Assert.Equal("one", Assert.Single(store.Load().Profiles).Id);
    }

    private sealed class Startup : IRunEntry
    {
        public string? Value;
        public bool DisabledBySystem => false;
        public string? Read() => Value;
        public void Write(string? command) => Value = command;
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void CleanupRemovesOnlyOwnedData(bool keep)
    {
        using var env = new OfflineEnvironment();
        var root = InstallRoot(env);
        var dir = env.Config.FullName;
        var store = new SettingsStore(dir);
        var registry = new Registration();
        var chrome = new ChromeIntegration(root, dir, registry);
        chrome.Enable();
        var entry = new Startup();
        var login = new LoginStartup(entry, Path.Combine(root, "Ytiv.Desktop.exe"));
        Assert.True(login.SetEnabled(true));
        if (keep) entry.Value = "other";
        var session = new DesktopSession(store, env.Clock);
        session.Save(new([new Ytiv.Core.FocusProfile("one", "学习")], LinkEnabled: true));
        var vault = new CredentialVault(dir);
        var manager = new CloudManager(session, vault);
        var id = Guid.NewGuid();
        manager.Commit(new(Source.Google, id, [new("one", "学习")]), [1]);
        var unknown = Guid.NewGuid();
        vault.Save(unknown, [2]);
        Cleanup.Run(store, login, chrome, keep);
        Assert.Null(registry.X64);
        Assert.Equal(keep ? "other" : null, entry.Value);
        Assert.Throws<FileNotFoundException>(() => vault.Load(id));
        Assert.Equal(new byte[] { 2 }, vault.Load(unknown));
        Assert.False(store.Load().LinkEnabled);
        Assert.Null(store.Load().Calendars);
        Assert.Equal(keep, File.Exists(store.FilePath));
        Assert.Equal(keep ? 1 : 0, store.Load().Profiles.Length);
    }

    [Fact]
    public void UninstallCleansCredentialsEvenWithDamagedPrimary()
    {
        using var env = new OfflineEnvironment();
        var root = InstallRoot(env);
        var dir = env.Config.FullName;
        var store = new SettingsStore(dir);
        var session = new DesktopSession(store, env.Clock);
        var vault = new CredentialVault(dir);
        var manager = new CloudManager(session, vault);
        var id = Guid.NewGuid();
        manager.Commit(new(Source.Google, id, [new("one", "学习")]), [1]);
        session.Save(session.Settings);
        File.WriteAllText(store.FilePath, "{");
        var entry = new Startup();
        var login = new LoginStartup(entry, Path.Combine(root, "Ytiv.Desktop.exe"));
        Assert.True(login.SetEnabled(true));
        var chrome = new ChromeIntegration(root, dir, new Registration());
        chrome.Enable();
        Assert.Throws<InvalidDataException>(() => Cleanup.Run(store, login, chrome, true));
        Assert.Equal("{", File.ReadAllText(store.FilePath));
        Assert.Throws<FileNotFoundException>(() => vault.Load(id));
        Assert.Null(entry.Value);
        Assert.True(chrome.Disabled);
    }
}
