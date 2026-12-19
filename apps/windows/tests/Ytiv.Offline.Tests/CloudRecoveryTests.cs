using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public sealed partial class CloudTests
{
    [Fact]
    public async Task OfflineEndedInstanceStaysClosedAfterClockRewind()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample().Replace("10:00:00", "09:07:00")));
        await cloud.Start();
        feed.Reply = () =>
        {
            var response = new HttpResponseMessage(System.Net.HttpStatusCode.TooManyRequests);
            response.Headers.RetryAfter = new(TimeSpan.FromMinutes(5));
            return Task.FromResult(response);
        };
        env.Clock.Advance(TimeSpan.FromMinutes(5));
        session.Tick();
        Assert.NotNull(session.Decision.Current);
        env.Clock.Advance(TimeSpan.FromMinutes(2));
        session.Tick();
        Assert.Null(session.Decision.Current);
        env.Clock.UtcNow -= TimeSpan.FromMinutes(1);
        session.SystemChanged(SystemChange.Clock);
        Assert.Equal(2, feed.Calls.Count);
        Assert.Null(session.Decision.Current);
        feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample()));
        env.Clock.Advance(TimeSpan.FromMinutes(3));
        session.Tick();
        Assert.NotNull(session.Decision.Current);
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task LockedCredentialCleanupSurvivesRestart(bool replace)
    {
        using var env = new OfflineEnvironment();
        var vault = new CredentialVault(env.Config.FullName);
        var manager = new CloudManager(Session(env), vault);
        var first = Google();
        var other = first with { Source = Source.Outlook, Id = Guid.NewGuid() };
        manager.Commit(other, [2]);
        manager.Commit(first, [1]);
        var replacement = Google();
        var path = Path.Combine(env.Config.FullName, "credentials", first.Id + ".bin");
        CloudManager restarted;
        using (File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            if (replace) manager.Commit(replacement, [3]);
            else manager.Disconnect(Source.Google);
            Assert.Contains("待清理", manager.Status);
            restarted = new CloudManager(Session(env), vault);
            await restarted.Start();
            Assert.Contains("待清理", restarted.Status);
            Assert.Equal(replace ? replacement.Id : (Guid?)null, restarted.Current?.Id);
        }
        await new CloudManager(Session(env), vault).Start();
        Assert.False(File.Exists(path));
        Assert.Equal(new byte[] { 2 }, vault.Load(other.Id));
        if (replace) Assert.Equal(new byte[] { 3 }, vault.Load(replacement.Id));
    }

    [Fact]
    public async Task ReconfirmingSameCalendarKeepsGrantAndSkip()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        await cloud.Start();
        var target = new AccessTarget(TargetKind.Application, "pad");
        Assert.True(session.BeginHold(target, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        Assert.True(session.HasGrant(target));
        async Task ConfirmAgain()
        {
            feed.Reply = () => Task.FromResult(Feed.Ok("""{"items":[{"id":"a","summary":"学习"}]}"""));
            var draft = await cloud.Prepare(Source.Google, "", _ => throw new Exception(), default);
            feed.Reply = () => Task.FromResult(Feed.Ok(Feed.Sample()));
            await cloud.Apply(draft, draft.Available, null, default);
        }
        await ConfirmAgain();
        Assert.True(session.HasGrant(target));
        Assert.True(session.RequestEnd("test"));
        env.Clock.Advance(TimeSpan.FromSeconds(60));
        session.ConfirmEnd();
        Assert.Null(session.Decision.Current);
        await ConfirmAgain();
        await cloud.Refresh();
        Assert.Null(session.Decision.Current);
        cloud.Commit(cloud.Current! with { Resources = [new("b", "学习")] });
        Assert.NotNull(session.Decision.Current);
    }

    [Theory]
    [InlineData(SystemChange.Resume)]
    [InlineData(SystemChange.Unlock)]
    [InlineData(SystemChange.TimeZone)]
    [InlineData(SystemChange.Clock)]
    public async Task SystemRefreshAtPollDeadlineReadsOnceAfterLocalExpiry(SystemChange change)
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (session, cloud) = Linked(env, feed);
        await cloud.Start();
        Assert.NotNull(session.Decision.Current);
        var activeAtRequest = new List<bool>();
        feed.Reply = () =>
        {
            activeAtRequest.Add(session.Decision.Current != null);
            return Task.FromResult(Feed.Ok("""{"items":[]}"""));
        };
        env.Clock.Advance(TimeSpan.FromMinutes(11));
        session.SystemChanged(change);
        Assert.Equal([false], activeAtRequest);
        Assert.Equal(2, feed.Calls.Count);
        session.Tick();
        Assert.Equal(2, feed.Calls.Count);
    }

    [Fact]
    public async Task RestoringBackupResumesCleanup()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        var vault = new CredentialVault(env.Config.FullName);
        var first = Google();
        vault.Save(first.Id, [1]);
        var settings = new DesktopSettings([], Calendars: new(null, [], PendingCleanup: [first.Id]));
        store.Save(settings);
        store.Save(settings);
        File.WriteAllText(store.FilePath, "{");
        var session = Session(env);
        var manager = new CloudManager(session, vault);
        await manager.Start();
        Assert.True(session.NeedsRecovery);
        session.Recover(true);
        Assert.Throws<FileNotFoundException>(() => vault.Load(first.Id));
    }

    [Fact]
    public async Task ReconfirmAtPollDeadlineReadsOnce()
    {
        using var env = new OfflineEnvironment();
        using var feed = new Feed();
        var (_, cloud) = Linked(env, feed);
        await cloud.Start();
        env.Clock.Advance(TimeSpan.FromMinutes(5));
        cloud.Commit(cloud.Current! with { Resources = [Study] });
        Assert.Equal(2, feed.Calls.Count);
    }

    [Fact]
    public void RejectMalformedReselectionBeforeComparingResources()
    {
        using var env = new OfflineEnvironment();
        var cloud = new CloudManager(Session(env), new(env.Config.FullName));
        var first = Google();
        cloud.Commit(first, [1]);
        Assert.Throws<InvalidDataException>(() => cloud.Commit(first with { Resources = [null!] }));
        Assert.Equal(first, cloud.Current);
    }
}
