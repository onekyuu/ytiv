using System.Text.Json;
using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Distribution;
using Ytiv.Desktop.Browser;

namespace Ytiv.Offline.Tests;

public class EdgeTests
{
    private sealed class RegistryStub : IHostRegistration
    {
        private readonly Dictionary<bool, string?> keys = [];
        public string? Read(bool x64) => keys.GetValueOrDefault(x64);
        public void Write(bool x64, string? value) => keys[x64] = value;
    }

    [Fact]
    public void BrowserConnectionsAreIndependent()
    {
        using var env = new OfflineEnvironment();
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        var mode = new FocusProfile("write", "写作") { WebsiteMode = ListMode.Allow };
        session.Save(new([mode]));
        Assert.Null(session.PlanManual(mode, null, 25));
        var browser = new BrowserSession(session, () => null);
        using var cases = JsonDocument.Parse(File.ReadAllText(Path.Combine(
            AppContext.BaseDirectory, "fixtures", "chrome-protocol.json")));
        byte[] Request(string key) => JsonSerializer.SerializeToUtf8Bytes(cases.RootElement.GetProperty(key));
        Assert.Null(browser.Reply(Request("edgeSync")));
        browser.Edge.Enable(true);
        browser.Observe(["chrome"]);
        browser.ObserveEdge(["edge"]);
        Assert.NotNull(browser.Reply(Request("edgeSync")));
        Assert.Null(browser.LastSync);
        env.Clock.Advance(TimeSpan.FromSeconds(5));
        Assert.False(browser.Restricts("edge"));
        env.Clock.Advance(TimeSpan.FromSeconds(6));
        Assert.NotNull(browser.Reply(Request("sync")));
        Assert.False(browser.Restricts("chrome"));
        Assert.True(browser.Restricts("edge"));
        env.Clock.Advance(TimeSpan.FromSeconds(11));
        Assert.NotNull(browser.Reply(Request("edgeSync")));
        Assert.False(browser.Restricts("edge"));
        Assert.True(browser.Restricts("chrome"));
        browser.Edge.Enable(false);
        Assert.Null(browser.Reply(Request("edgeSync")));
        Assert.Null(browser.Reply("""{"type":"sync","browser":"other","v":1,"incognito":false}"""u8.ToArray()));
    }

    [Fact]
    public void ModifiedEdgeManifestDoesNotReactivateAfterRemoval()
    {
        using var env = new OfflineEnvironment();
        var root = env.Config.FullName;
        File.WriteAllText(Path.Combine(root, "Ytiv.Host.exe"), "host");
        File.WriteAllText(Path.Combine(Directory.CreateDirectory(Path.Combine(root, "Chrome")).FullName,
            "worker.js"), "worker");
        var registry = new RegistryStub();
        var edge = new ChromeIntegration(root, root, registry, true);
        edge.Enable();
        var file = registry.Read(false)!;
        File.WriteAllText(file, "foreign");
        Assert.Throws<IOException>(edge.Remove);
        Assert.Equal("foreign", File.ReadAllText(file));
        Assert.True(new ChromeIntegration(root, root, registry, true).Disabled);
    }

    [Fact]
    public void SeparateEdgeRegistrationAndSharedFiles()
    {
        using var env = new OfflineEnvironment();
        var root = env.Config.FullName;
        File.WriteAllText(Path.Combine(root, "Ytiv.Host.exe"), "host");
        var source = Directory.CreateDirectory(Path.Combine(root, "Chrome")).FullName;
        File.WriteAllText(Path.Combine(source, "worker.js"), "worker");
        var a = new RegistryStub();
        var b = new RegistryStub();
        var chrome = new ChromeIntegration(root, root, a);
        var edge = new ChromeIntegration(root, root, b, true);
        Assert.True(edge.Disabled);
        chrome.Enable();
        edge.Enable();
        Assert.Equal(b.Read(true), b.Read(false));
        Assert.NotEqual(a.Read(true), b.Read(true));
        using var manifest = JsonDocument.Parse(File.ReadAllBytes(b.Read(true)!));
        Assert.Equal("local.ytiv.windows.edge", manifest.RootElement.GetProperty("name").GetString());
        chrome.Remove();
        Assert.True(chrome.Disabled);
        Assert.False(edge.Disabled);
        Assert.True(File.Exists(Path.Combine(edge.Export, "worker.js")));
        chrome.Enable();
        edge.Remove();
        Assert.True(edge.Disabled);
        Assert.True(File.Exists(a.Read(true)));
        Assert.True(File.Exists(Path.Combine(chrome.Export, "worker.js")));
        b.Write(false, "foreign");
        Assert.Throws<IOException>(edge.Enable);
        Assert.Equal("foreign", b.Read(false));
    }
}
