using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public sealed partial class CloudTests
{
    private static readonly Resource Study = new("a", "学习");
    private static Connection Google() => new(Source.Google, Guid.NewGuid(), [Study]);

    private static DesktopSession Session(OfflineEnvironment env) =>
        new(new SettingsStore(env.Config.FullName), env.Clock);

    [Fact]
    public void SelectionSurvivesDisabledRestartAndDisconnect()
    {
        using var env = new OfflineEnvironment();
        var session = Session(env);
        var vault = new CredentialVault(env.Config.FullName);
        var cloud = new CloudManager(session, vault);
        var selected = Google() with { Resources = [Study, new("b", "学习"), new("c", "其他")] };
        cloud.Commit(selected, [1]);
        session.Save(session.Settings with { LinkEnabled = true });
        session.Save(session.Settings with { LinkEnabled = false });
        var restored = new CloudManager(Session(env), vault);
        Assert.Equal(Source.Google, restored.Current?.Source);
        Assert.Equal(["a","b","c"], restored.Current!.Resources.Select(r => r.Id));
        Assert.Equal(["学习","其他"], restored.Names);
        Assert.False(Session(env).Settings.LinkEnabled);
        Assert.Throws<InvalidDataException>(() => restored.Commit(selected with { Source = Source.Notion }, [2]));
        restored.Disconnect(Source.Google);
        Assert.Null(new CloudManager(Session(env), vault).Current);
        Assert.Throws<FileNotFoundException>(() => vault.Load(selected.Id));
    }

    private sealed class Feed : HttpMessageHandler
    {
        public List<Uri> Calls { get; } = [];
        public Func<Task<HttpResponseMessage>> Reply = () => Task.FromResult(Ok(Sample()));
        public static string Sample(string name = "google") =>
            File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fixtures", "calendars", name + ".json"));
        public static HttpResponseMessage Ok(string json) => new() { Content = new StringContent(json) };

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Calls.Add(request.RequestUri!);
            return Reply();
        }
    }

    private static (DesktopSession, CloudManager) Linked(OfflineEnvironment env, Feed feed)
    {
        env.Clock.UtcNow = DateTimeOffset.Parse("2026-12-20T00:00:00Z");
        var session = Session(env);
        session.Save(new([new FocusProfile("study", "学习") { Tags = ["#jp"], AppIds = ["pad"],
            ApplicationMode = ListMode.Block }], LinkEnabled: true));
        var manager = new CloudManager(session, new(env.Config.FullName), new(new(feed)),
            (_, data, _, _) => Task.FromResult(new Access("test", data)));
        manager.Commit(Google(), [1]);
        return (session, manager);
    }

    [Fact]
    public async Task PollWakeManualAndLatePages()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        await cloud.Start();
        Assert.NotNull(session.Decision.Current);
        var query = System.Web.HttpUtility.ParseQueryString(Assert.Single(feed.Calls).Query);
        Assert.Equal(env.Clock.UtcNow.AddDays(7), DateTimeOffset.Parse(query["timeMax"]!));
        env.Clock.Advance(TimeSpan.FromMinutes(4));
        session.Tick();
        Assert.Single(feed.Calls);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        Assert.Equal(2, feed.Calls.Count);
        session.SystemChanged(SystemChange.Resume);
        Assert.Equal(3, feed.Calls.Count);
        feed.Reply = () => Task.FromResult(Feed.Ok("""{"items":[],"nextPageToken":"same"}"""));
        await cloud.Refresh();
        Assert.NotNull(session.Decision.Current);
        Assert.Contains("不完整", cloud.Status);
        var slow = new TaskCompletionSource<HttpResponseMessage>();
        feed.Reply = () => slow.Task;
        var old = cloud.Refresh();
        feed.Reply = () => Task.FromResult(Feed.Ok("""{"items":[]}"""));
        session.SystemChanged(SystemChange.Clock);
        Assert.Null(session.Decision.Current);
        slow.SetResult(Feed.Ok(Feed.Sample()));
        await old;
        Assert.Null(session.Decision.Current);
        Assert.All(feed.Calls, uri => Assert.Contains("/calendars/a/events", uri.AbsolutePath));
    }

    [Fact]
    public async Task ThrottleOfflineAndMonotonicExpiry()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        var item = System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(Feed.Sample())
            .GetProperty("items")[0].GetRawText();
        var later = item.Replace("g1", "g2").Replace("09:00", "09:06");
        feed.Reply = () => Task.FromResult(Feed.Ok("{\"items\":[" + item + "," + later + "]}"));
        await cloud.Start();
        var first = session.Decision.Current!.Event.Id;
        feed.Reply = () =>
        {
            var response = new HttpResponseMessage(System.Net.HttpStatusCode.TooManyRequests);
            response.Headers.RetryAfter = new(TimeSpan.FromMinutes(2));
            return Task.FromResult(response);
        };
        env.Clock.Advance(TimeSpan.FromMinutes(5));
        session.Tick();
        feed.Reply = () => throw new HttpRequestException();
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        await cloud.Refresh();
        Assert.Equal(2, feed.Calls.Count);
        Assert.Equal(first, session.Decision.Current?.Event.Id);
        Assert.Contains("等待", cloud.Status);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        Assert.Equal(3, feed.Calls.Count);
        env.Clock.UtcNow -= TimeSpan.FromMinutes(2);
        env.Clock.Advance(TimeSpan.FromMinutes(3));
        session.Tick();
        Assert.Null(session.Decision.Current);
        Assert.NotNull(cloud.LastSuccess);
        Assert.Contains("失效", cloud.Status);
    }

    [Fact]
    public async Task RevokeReconnectAndDisconnectOnlyOne()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        var first = cloud.Current!;
        var vault = new CredentialVault(env.Config.FullName);
        var outlook = first with { Source = Source.Outlook, Id = Guid.NewGuid() };
        cloud.Commit(outlook, [2]);
        cloud.Commit(first);
        await cloud.Start();
        Assert.NotNull(session.Decision.Current);
        cloud.Disconnect(Source.Outlook);
        Assert.Throws<FileNotFoundException>(() => vault.Load(outlook.Id));
        Assert.NotNull(session.Decision.Current);
        feed.Reply = () => Task.FromResult(new HttpResponseMessage(System.Net.HttpStatusCode.Unauthorized));
        await cloud.Refresh();
        Assert.Null(session.Decision.Current);
        Assert.Contains("重新连接", cloud.Status);
        Assert.Equal(3, feed.Calls.Count);
        Assert.Equal(first, cloud.Current);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample()));
        cloud.Commit(Google(), [3]);
        await cloud.Refresh();
        Assert.NotNull(session.Decision.Current);
        Assert.Throws<FileNotFoundException>(() => vault.Load(first.Id));
        cloud.Disconnect(Source.Google);
        Assert.Null(session.Decision.Current);
        Assert.False(session.Settings.LinkEnabled);
        Assert.Null(cloud.Current);
    }

    [Fact]
    public async Task SwitchRestartAndReturnClearsOldFocus()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        await cloud.Start();
        var first = cloud.Current!;
        Assert.True(session.BeginHold(new(TargetKind.Application, "pad"), "synthetic"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        Assert.Single(session.ActiveGrants);
        var other = new Connection(Source.Outlook, Guid.NewGuid(), [new("other", "工作")]);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample("outlook")));
        cloud.Commit(other, [2]);
        Assert.Empty(session.ActiveGrants);
        Assert.Equal("graph.microsoft.com", feed.Calls.Last().Host);
        Assert.Equal("工作", session.Decision.Current?.Event.Calendar);
        var restored = Session(env);
        var manager = new CloudManager(restored, new(env.Config.FullName), new(new(feed)),
            (_, data, _, _) => Task.FromResult(new Access("test", data)));
        await manager.Start();
        Assert.Equal("graph.microsoft.com", feed.Calls.Last().Host);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample()));
        manager.Commit(manager.Find(Source.Google)!);
        Assert.Equal(first.Id, manager.Current!.Id);
        Assert.Equal("a", Assert.Single(manager.Current.Resources).Id);
        Assert.Equal("学习", restored.Decision.Current?.Event.Calendar);
        Assert.Equal(4, feed.Calls.Count);
        restored.Save(restored.Settings with { LinkEnabled = false });
        env.Clock.Advance(TimeSpan.FromMinutes(6));
        restored.Tick();
        Assert.Equal(4, feed.Calls.Count);
        restored.Save(restored.Settings with { LinkEnabled = true });
        Assert.Equal(5, feed.Calls.Count);
    }

    [Fact]
    public async Task SwitchPreflightPreservesCurrentOnFailure()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, setup) = Linked(env, feed);
        var google = setup.Current!;
        setup.Commit(google with { Id = Guid.NewGuid(), Source = Source.Outlook }, [2]);
        var mode = "normal";
        int interactive = 0;
        var vault = new CredentialVault(env.Config.FullName);
        var cloud = new CloudManager(session, vault, new(new(feed)), (source, data, _, _) =>
        {
            if (source == Source.Google && mode == "offline") throw new HttpRequestException();
            if (source == Source.Google && mode == "expired") throw new ReconnectException();
            return Task.FromResult(new Access("test", data));
        });
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample("outlook")));
        await cloud.Start();
        var current = session.Decision.Current;
        Assert.NotNull(current);
        Task<Access> Login(CancellationToken ct) { interactive++; throw new OperationCanceledException(); }
        feed.Reply = () => Task.FromResult(Feed.Ok("""{"items":[{"id":"a","summary":"学习"}]}"""));
        Task<Draft> Prepare() => cloud.Prepare(Source.Google, "", Login, default);
        var draft = await Prepare();
        Assert.Equal(google.Id, draft.Previous?.Id);
        Assert.Equal(Study, Assert.Single(draft.Available));
        mode = "offline";
        await Assert.ThrowsAsync<HttpRequestException>(Prepare);
        Assert.Equal(0, interactive);
        mode = "expired";
        await Assert.ThrowsAnyAsync<OperationCanceledException>(Prepare);
        Assert.Equal(1, interactive);
        mode = "normal";
        draft = await Prepare();
        using (File.Open(new SettingsStore(env.Config.FullName).FilePath, FileMode.Open, FileAccess.Read, FileShare.None))
            await Assert.ThrowsAnyAsync<IOException>(() => cloud.Apply(draft, [Study], null, default));
        Assert.Equal(current, session.Decision.Current);
        Assert.Equal(Source.Outlook, cloud.Current?.Source);
        Assert.Equal(new byte[] { 1 }, vault.Load(google.Id));
        Assert.Equal(3, feed.Calls.Count);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample()));
        await cloud.Apply(draft, [Study], null, default);
        Assert.Equal(Source.Google, cloud.Current?.Source);
        Assert.NotNull(session.Decision.Current);
    }

    [Fact]
    public async Task SwitchPartialResourceLossKeepsAccessibleCalendar()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        cloud.Commit(cloud.Current! with { Resources = [Study, new("lost", "不可用")] });
        feed.Reply = () => Task.FromResult(feed.Calls.Last().AbsolutePath.Contains("/lost/")
            ? new HttpResponseMessage(System.Net.HttpStatusCode.NotFound) : Feed.Ok(Feed.Sample()));
        await cloud.Start();
        Assert.Equal("学习", session.Decision.Current?.Event.Calendar);
        Assert.Contains("重新选择", cloud.Status);
        feed.Reply = () => Task.FromResult(Feed.Ok("""{"items":[{"id":"a","summary":"新名称"}]}"""));
        var draft = await cloud.Prepare(Source.Google, "", _ => throw new Exception(), default);
        Assert.True(draft.Renamed);
    }

    [Fact]
    public async Task SwitchLateRenewalCannotReviveDisconnectedAccount()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, setup) = Linked(env, feed);
        var id = setup.Current!.Id;
        var vault = new CredentialVault(env.Config.FullName);
        var late = new TaskCompletionSource<Access>();
        int attempts = 0;
        var manager = new CloudManager(session, vault, new(new(feed)), (_, _, _, _) =>
        {
            attempts++;
            return late.Task;
        });
        var refresh = manager.Start();
        var preparing = manager.Prepare(Source.Google, "", _ => throw new Exception(), default);
        Assert.Equal(1, attempts);
        manager.Disconnect(Source.Google);
        late.SetResult(new("ignored", [2]));
        await refresh;
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => preparing);
        Assert.Empty(feed.Calls);
        Assert.Throws<FileNotFoundException>(() => vault.Load(id));
    }

    [Fact]
    public async Task ContractRateLimitSurvivesSwitchAndPreflight()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        feed.Reply = () =>
        {
            var response = new HttpResponseMessage(System.Net.HttpStatusCode.Forbidden)
            {
                Content = new StringContent("""{"error":{"errors":[{"reason":"userRateLimitExceeded"}]}}""")
            };
            response.Headers.RetryAfter = new(TimeSpan.FromSeconds(75));
            return Task.FromResult(response);
        };
        await cloud.Start();
        var old = cloud.Current!;
        session.Save(session.Settings with { LinkEnabled = false });
        session.Save(session.Settings with { LinkEnabled = true });
        await Assert.ThrowsAsync<RetryException>(() =>
            cloud.Prepare(Source.Google, "", _ => throw new Exception(), default));
        Assert.Single(feed.Calls);
        Assert.Equal(old, cloud.Current);
    }
}
