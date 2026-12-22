using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Ytiv.Core;
using Ytiv.NativeMessaging;
using Ytiv.Desktop;
using Ytiv.Desktop.Browser;

namespace Ytiv.Offline.Tests;

[Collection(nameof(NativePipeCollection))]
public class BrowserTests
{
    private static readonly JsonNode Example = JsonNode.Parse(File.ReadAllBytes(
        Path.Combine(AppContext.BaseDirectory, "fixtures", "chrome-protocol.json")))!;
    private static byte[] Message(string name) => JsonSerializer.SerializeToUtf8Bytes(Example[name]);
    private static DesktopSession Focus(OfflineEnvironment env)
    {
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        session.Save(new([new FocusProfile("interview", "面试")
        {
            Tags = ["#jp"], WebsiteMode = ListMode.Block, Domains = ["youtube.com"]
        }], LinkEnabled: true));
        session.Publish([new("one", env.Clock.UtcNow, env.Clock.UtcNow.AddHours(1), Title: "私有 #jp")]);
        return session;
    }

    [Fact]
    public void OnlyAllowSnapshotSendsPageHashes()
    {
        using var env = new OfflineEnvironment();
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        var profile = new FocusProfile("read", "阅读")
        {
            Tags = ["#read"], WebsiteMode = ListMode.Allow, Domains = ["work.test"],
            AllowedPages = ["https://www.bilibili.com/video/BV1AbC2De3Fg",
                "https://www.youtube.com/watch?v=aBcdEFg_1-2", "https://example.org/Docs?id=12"]
        };
        session.Save(new([profile], LinkEnabled: true));
        var browser = new BrowserSession(session, () => null, "client-A");
        var item = new FocusEvent("one", env.Clock.UtcNow, env.Clock.UtcNow.AddSeconds(2000), Title: "#read");
        session.Publish([item]);
        JsonNode Snapshot() => JsonNode.Parse(browser.Reply(Message("sync"))!)!;
        Assert.True(JsonNode.DeepEquals(Example["pageState"], Snapshot()));
        session.Save(new([profile with { WebsiteMode = ListMode.Block }], LinkEnabled: true));
        Assert.True(JsonNode.DeepEquals(Example["pageState"], Snapshot()));
        session.Publish([item with { Id = "two" }]);
        var state = Snapshot();
        Assert.Equal("block", state["mode"]!.GetValue<string>());
        Assert.False(state.AsObject().ContainsKey("pageHashes"));
    }

    [Fact]
    public void SnapshotUsesSharedProtocolAndSafeDeadline()
    {
        using var env = new OfflineEnvironment();
        var session = Focus(env);
        var browser = new BrowserSession(session, () => TimeSpan.FromSeconds(2000), "client-A");
        Assert.NotNull(browser.Reply("""{"type":"ping"}"""u8.ToArray()));
        Assert.Null(browser.LastSync);
        foreach (var invalid in Example["invalidRequests"]!.AsArray())
            Assert.Null(browser.Reply(JsonSerializer.SerializeToUtf8Bytes(invalid)));
        var state = browser.Reply(Message("sync"));
        Assert.True(JsonNode.DeepEquals(Example["state"], JsonNode.Parse(state!)));
        Assert.Equal(TimeSpan.Zero, browser.LastSync);
        env.Clock.Advance(TimeSpan.FromSeconds(1));
        Assert.Equal(state, browser.Reply(Message("sync")));
        session.Publish([]);
        Assert.True(JsonNode.DeepEquals(Example["clear"], JsonNode.Parse(browser.Reply(Message("sync"))!)));
        var restarted = new BrowserSession(session, () => null);
        Assert.NotEqual("client-A", JsonNode.Parse(restarted.Reply(Message("sync"))!)!["instance"]!.GetValue<string>());
    }

    [Fact]
    public void UnlockOnlyOpensPromptForCurrentExactHost()
    {
        using var env = new OfflineEnvironment();
        var session = Focus(env);
        var browser = new BrowserSession(session, () => null, "client-A");
        var prompts = new List<AccessTarget>();
        browser.RequestAccess += prompts.Add;
        browser.Reply(Message("sync"));
        var target = new AccessTarget(TargetKind.Website, "www.youtube.com");
        var request = Message("unlock");
        Assert.NotNull(browser.Reply(request));
        Assert.Equal(target, Assert.Single(prompts));
        Assert.False(session.HasGrant(target));
        Assert.True(session.BeginHold(target, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        var result = JsonNode.Parse(browser.Reply(request)!)!;
        Assert.False(result["accepted"]!.GetValue<bool>());
        Assert.Single(prompts);
        var snapshot = JsonNode.Parse(browser.Reply(Message("sync"))!)!;
        Assert.Equal(210000, snapshot["grants"]!["www.youtube.com"]!.GetValue<long>());
        Assert.Null(snapshot["grants"]!["youtube.com"]);
        Assert.Equal(2, snapshot["revision"]!.GetValue<int>());
        env.Clock.Advance(TimeSpan.FromMinutes(3));
        session.Tick();
        Assert.Empty(JsonNode.Parse(browser.Reply(Message("sync"))!)!["grants"]!.AsObject());
        Assert.False(JsonNode.Parse(browser.Reply(request)!)!["accepted"]!.GetValue<bool>());
        Assert.Single(prompts);
    }

    [Fact]
    public void FallbackOnlyAfterTenSecondsOfMissingSync()
    {
        using var env = new OfflineEnvironment();
        var session = Focus(env);
        var browser = new BrowserSession(session, () => null);
        const string chrome = @"exe:C:\PROGRAM FILES\GOOGLE\CHROME\APPLICATION\CHROME.EXE";
        browser.Observe([chrome]);
        env.Clock.Advance(TimeSpan.FromSeconds(5));
        browser.Observe([chrome]);
        Assert.False(browser.Restricts(chrome));
        env.Clock.Advance(TimeSpan.FromSeconds(5));
        browser.Observe([chrome]);
        Assert.False(browser.Restricts(chrome));
        env.Clock.Advance(TimeSpan.FromMilliseconds(1));
        browser.Observe([chrome]);
        Assert.True(browser.Restricts(chrome));
        Assert.False(browser.Restricts(@"exe:C:\OTHER\CHROME.EXE"));
        browser.Reply(Message("sync"));
        Assert.False(browser.Restricts(chrome));
        Assert.False(browser.Incognito);
        browser.Observe([]);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        browser.Observe([chrome]);
        Assert.False(browser.Restricts(chrome));
        session.Publish([]);
        env.Clock.Advance(TimeSpan.FromSeconds(11));
        browser.Observe([chrome]);
        Assert.False(browser.Restricts(chrome));
    }

    [Fact]
    public async Task FullRelayReturnsCurrentSnapshotAndRejectsStaleUnlock()
    {
        using var env = new OfflineEnvironment();
        var session = Focus(env);
        var browser = new BrowserSession(session, () => TimeSpan.FromSeconds(2000), "client-A");
        var name = "ytiv-test-" + Guid.NewGuid().ToString("N");
        using var server = new PipeListener(name, bytes => Task.FromResult(browser.Reply(bytes)));
        using var pipe = new LocalPipe(name);
        async Task<JsonNode> RoundTrip(string key)
        {
            var bytes = Message(key);
            using var input = new MemoryStream([.. BitConverter.GetBytes(bytes.Length), .. bytes]);
            using var output = new MemoryStream();
            Assert.Equal(0, await Frames.Relay([Frames.Origin, "--parent-window=0"], input, output, pipe.Send));
            return JsonNode.Parse(output.ToArray().AsSpan(4))!;
        }
        Assert.True(JsonNode.DeepEquals(Example["state"], await RoundTrip("sync")));
        browser.RequestAccess += _ => throw new InvalidOperationException("stale");
        session.Publish([]);
        Assert.True(JsonNode.DeepEquals(Example["clear"], await RoundTrip("sync")));
        Assert.False((await RoundTrip("unlock"))["accepted"]!.GetValue<bool>());
    }
}
