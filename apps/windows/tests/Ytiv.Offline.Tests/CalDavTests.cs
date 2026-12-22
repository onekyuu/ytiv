using System.Net;
using System.Text.Json;
using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public class CalDavTests
{
    private const string Base = "https://dav.example.org";
    private static readonly Dictionary<string, string> Samples =
        JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(
            Path.Combine(AppContext.BaseDirectory, "fixtures", "calendars", "caldav.json")))!;

    private sealed class Script(params (int Status, string Body)[] replies) : HttpMessageHandler
    {
        public List<(string Method, string Url, string Depth, string Body)> Calls { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var (status, body) = replies[Calls.Count];
            Calls.Add((request.Method.Method, request.RequestUri!.AbsoluteUri,
                request.Headers.GetValues("Depth").Single(), await request.Content!.ReadAsStringAsync(ct)));
            var response = new HttpResponseMessage((HttpStatusCode)status) { Content = new StringContent(body) };
            if (status == 302) response.Headers.Location = new Uri(body, UriKind.RelativeOrAbsolute);
            if (status == 429) response.Headers.RetryAfter = new(TimeSpan.FromSeconds(45));
            return response;
        }
    }

    [Fact]
    public async Task RejectsUnsafeDiscoveryAndClassifiesFailures()
    {
        foreach (var address in new[] { "http://dav.example.org", "https://name:password@dav.example.org", Base + "/?secret=x" })
            Assert.Throws<ArgumentException>(() => new CalDavAccount(address, "demo", "test"));
        var account = new CalDavAccount(Base + "/dav/", "demo", "test");
        foreach (var response in new[] { (302, "https://other.example.org/"), (302,"//dav.example.org:8443/"),
            (207, Samples["entry"].Replace("/user/", "https://else.test/")),
            (207, "<!DOCTYPE d:multistatus>" + Samples["direct"]),
            (207, Samples["direct"].Replace("200 OK", "403 Forbidden")) })
        {
            var script = new Script(response);
            using var client = new CalDavClient(account, script);
            await Assert.ThrowsAsync<InvalidOperationException>(() => client.Calendars());
            Assert.Single(script.Calls);
        }
        using var failed = new CalDavClient(account, new Script((401, ""), (429, "")));
        await Assert.ThrowsAsync<ReconnectException>(() => failed.Calendars());
        var retry = await Assert.ThrowsAsync<RetryException>(() => failed.Calendars());
        Assert.Equal(TimeSpan.FromSeconds(45), retry.Delay);
        var fallback = new Script((405, ""), (207, Samples["direct"]));
        using var root = new CalDavClient(new(Base, "demo", "test"), fallback);
        Assert.Single(await root.Calendars());
        Assert.Equal(Base + "/", fallback.Calls.Last().Url);
    }

    [Fact]
    public async Task ExpandedWindowKeepsOccurrenceAndText()
    {
        var moved = Samples["events"].Replace("DTSTART:20261220T003000Z", "DTSTART:20261220T004500Z");
        var script = new Script((207,Samples["direct"]), (207,Samples["events"]), (207,moved),
            (207,Samples["empty"]), (207,Samples["unexpanded"]));
        using var client = new CalDavClient(new(Base + "/home/work/", "demo", "synthetic"), script);
        var work = Assert.Single(await client.Calendars());
        var start = DateTimeOffset.Parse("2026-12-20T00:00:00Z");
        var id = Guid.NewGuid();
        var events = await client.Events(work, id, start);
        Assert.Equal<double>([1800, 86400, -1800], events.Select(e => (e.Start - start).TotalSeconds));
        Assert.Equal<double>([5400, 90000, 1800], events.Select(e => (e.End - start).TotalSeconds));
        Assert.Equal(3, events.DistinctBy(e => e.Id).Count());
        Assert.Equal("Draft, report", events[0].Title);
        Assert.Equal("Intro\n#write", events[0].Notes);
        Assert.Equal("Writing", events[0].Calendar);
        var changed = await client.Events(work, id, start);
        Assert.Equal(events[0].Id, changed[0].Id);
        Assert.NotEqual(events[0].Start, changed[0].Start);
        Assert.Empty(await client.Events(work, id, start));
        await Assert.ThrowsAsync<InvalidOperationException>(() => client.Events(work, id, start));
        Assert.All(script.Calls.Skip(1), call =>
        {
            Assert.Equal("REPORT", call.Method);
            Assert.Equal("1", call.Depth);
            Assert.Equal(Base + "/home/work/", call.Url);
            Assert.Contains("expand", call.Body);
            Assert.Contains("20261220T000000Z", call.Body);
            Assert.Contains("20261227T000000Z", call.Body);
        });
    }

    [Fact]
    public async Task PollsCalDavAfterOneMinute()
    {
        using var env = new OfflineEnvironment();
        using var http = new HttpClient(new Script());
        var session = new DesktopSession(new SettingsStore(env.Config.FullName), env.Clock);
        session.Save(session.Settings with { LinkEnabled = true });
        var scripts = new Queue<Script>([new((207, Samples["direct"])),
            new((207, Samples["direct"]), (207, Samples["empty"])), new((207, Samples["empty"]))]);
        var reader = new CalendarReader(http, scripts.Dequeue);
        var cloud = new CloudManager(session, new(env.Config.FullName), reader, new Accounts(http).Silent);
        var account = new CalDavAccount(Base + "/home/work/", "demo", "synthetic");
        var draft = await cloud.Prepare(Source.CalDAV, _ => Task.FromResult(account.Authorize()), default);
        cloud.Apply(draft, draft.Available, default);
        await cloud.Start();
        Assert.Equal(env.Clock.UtcNow, cloud.LastSuccess);
        env.Clock.Advance(TimeSpan.FromSeconds(59));
        session.Tick();
        Assert.Equal(DateTimeOffset.UnixEpoch, cloud.LastSuccess);
        env.Clock.Advance(TimeSpan.FromSeconds(1));
        session.Tick();
        Assert.Equal(env.Clock.UtcNow, cloud.LastSuccess);
    }

    [Fact]
    public async Task PollReusesOnlyValidDirectoryAndAlwaysReadsEvents()
    {
        using var env = new OfflineEnvironment();
        using var http = new HttpClient(new Script());
        var session = new DesktopSession(new SettingsStore(env.Config.FullName), env.Clock);
        session.Save(session.Settings with { LinkEnabled = true });
        var directory = (207, Samples["direct"]);
        var empty = (207, Samples["empty"]);
        var events = (207, Samples["events"]);
        var first = new Script(directory, events);
        var second = new Script(empty);
        var expired = new Script(directory, empty);
        var gone = new Script((404, ""));
        var recovered = new Script(directory, events);
        var reset = new Script(directory, empty);
        var scripts = new Queue<Script>([new(directory), first, second, new(events), expired, gone, recovered, reset]);
        var reader = new CalendarReader(http, scripts.Dequeue);
        var cloud = new CloudManager(session, new(env.Config.FullName), reader, new Accounts(http).Silent);
        var account = new CalDavAccount(Base + "/home/work/", "demo", "synthetic");
        var draft = await cloud.Prepare(Source.CalDAV, _ => Task.FromResult(account.Authorize()), default);
        cloud.Apply(draft, draft.Available, default);
        env.Clock.UtcNow = DateTimeOffset.FromUnixTimeSeconds(1797724800);
        await cloud.Start();
        Assert.Equal(["PROPFIND", "REPORT"], first.Calls.Select(c => c.Method));
        Assert.Contains("3 项", cloud.Status);
        env.Clock.Advance(TimeSpan.FromSeconds(60));
        await cloud.Refresh();
        Assert.Equal("REPORT", Assert.Single(second.Calls).Method);
        Assert.Contains("0 项", cloud.Status);
        env.Clock.Advance(TimeSpan.FromSeconds(239));
        await cloud.Refresh();
        // The event on the original upper bound is now inside the seven-day window.
        Assert.Contains("4 项", cloud.Status);
        env.Clock.Advance(TimeSpan.FromSeconds(1));
        await cloud.Refresh();
        Assert.Equal(["PROPFIND", "REPORT"], expired.Calls.Select(c => c.Method));
        await cloud.Refresh();
        Assert.Equal("REPORT", Assert.Single(gone.Calls).Method);
        Assert.True(cloud.HasIssue);
        await cloud.Refresh();
        Assert.Equal(["PROPFIND", "REPORT"], recovered.Calls.Select(c => c.Method));
        session.Save(session.Settings with { LinkEnabled = false });
        session.Save(session.Settings with { LinkEnabled = true });
        Assert.Equal(["PROPFIND", "REPORT"], reset.Calls.Select(c => c.Method));
    }

    [Fact]
    public async Task ConfirmRestoreSwitchAndRevoke()
    {
        using var env = new OfflineEnvironment();
        using var http = new HttpClient(new Script());
        var accounts = new Accounts(http);
        var store = new SettingsStore(env.Config.FullName);
        var vault = new CredentialVault(env.Config.FullName);
        var scripts = new Queue<Script>([new((207, Samples["direct"])),
            new((207, Samples["direct"]), (207, Samples["events"])), new((401,""))]);
        var reader = new CalendarReader(http, () => scripts.Dequeue());
        var session = new DesktopSession(store, env.Clock);
        var cloud = new CloudManager(session, vault, reader, accounts.Silent);
        cloud.Commit(new(Source.Google, Guid.NewGuid(), [new("g","Work")]), [1]);
        var account = new CalDavAccount(Base + "/home/work/", "demo", "synthetic");
        var draft = await cloud.Prepare(Source.CalDAV, _ => Task.FromResult(account.Authorize()), default);
        Assert.Equal(Source.Google, cloud.Current!.Source);
        Assert.Null(cloud.Find(Source.CalDAV));
        cloud.Apply(draft, draft.Available, default);
        var id = cloud.Current!.Id;
        Assert.False(session.Settings.LinkEnabled);
        Assert.NotNull(cloud.Find(Source.Google));
        string config = File.ReadAllText(store.FilePath);
        foreach (var part in new[] { "dav.example.org", "/home/work/", "demo", "synthetic" })
            Assert.DoesNotContain(part, config);
        var active = new DesktopSession(store, env.Clock);
        active.Save(active.Settings with { Profiles = [new Ytiv.Core.FocusProfile("id","Writing") { Tags = ["#write"] }], LinkEnabled = true });
        env.Clock.UtcNow = DateTimeOffset.Parse("2026-12-20T00:40:00Z");
        var next = new CloudManager(active, vault, reader, accounts.Silent);
        await next.Start();
        Assert.Equal("Writing", active.Decision.Current?.Profile.Name);
        next.Disconnect(Source.Google);
        Assert.Equal(Source.CalDAV, next.Current!.Source);
        await next.Refresh();
        Assert.True(next.NeedsReconnect);
        Assert.Null(active.Decision.Current);
        next.Disconnect(Source.CalDAV);
        Assert.Null(next.Current);
        Assert.False(active.Settings.LinkEnabled);
        Assert.False(File.Exists(Path.Combine(env.Config.FullName,"credentials",id + ".bin")));
    }

    [Fact]
    public async Task ForbiddenSiblingDoesNotHideReadableCalendarOrTruncateReport()
    {
        var replies = new Script((207,Samples["principal"]), (207,Samples["partialHome"]),
            (207,Samples["partialReport"]), (207,Samples["invalidReport"]));
        using var client = new CalDavClient(new(Base + "/user/", "demo", "synthetic"), replies);
        var work = Assert.Single(await client.Calendars());
        for (int i = 0; i < 2; i++)
            await Assert.ThrowsAsync<InvalidOperationException>(() =>
                client.Events(work, Guid.NewGuid(), DateTimeOffset.FromUnixTimeSeconds(1797724800)));
    }

    [Fact]
    public async Task DiscoverAndSelectEventCollections()
    {
        var script = new Script((302,"/dav/"), (207,Samples["entry"]), (207,Samples["principal"]), (207,Samples["home"]));
        using var client = new CalDavClient(new(Base, "demo", "synthetic"), script);
        var item = Assert.Single(await client.Calendars());
        Assert.Equal("Writing", item.Name);
        Assert.DoesNotContain("/", item.Id);
        Assert.Equal(new[] { "/.well-known/caldav", "/dav/", "/user/", "/home/" }.Select(path => Base + path),
            script.Calls.Select(c => c.Url));
        Assert.Equal(["0", "0", "0", "1"], script.Calls.Select(c => c.Depth));
        Assert.All(script.Calls, call => Assert.Equal("PROPFIND", call.Method));
        using var direct = new CalDavClient(new(Base + "/home/work/", "demo", "synthetic"), new Script((207, Samples["direct"])));
        Assert.Equal(item, Assert.Single(await direct.Calendars()));
    }
}
