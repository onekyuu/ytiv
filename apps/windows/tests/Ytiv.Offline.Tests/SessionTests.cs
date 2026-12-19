using System.Text.Json;
using Ytiv.Core;
using Ytiv.Desktop;

namespace Ytiv.Offline.Tests;

public class SessionTests
{
    private static DesktopSession Linked(OfflineEnvironment env)
    {
        var store = new SettingsStore(env.Config.FullName);
        var study = new FocusProfile("study", "学习") { Tags = ["#study"], AppIds = ["pad"], ApplicationMode = ListMode.Block };
        store.Save(new([study], LinkEnabled: true));
        return new DesktopSession(store, env.Clock);
    }

    [Fact]
    public void BackgroundTickAdvancesAdjacentSharedEvents()
    {
        using var env = new OfflineEnvironment();
        var session = Linked(env);
        using var data = JsonDocument.Parse(File.ReadAllBytes(
            Path.Combine(AppContext.BaseDirectory, "fixtures", "focus-timelines.json")));
        var timeline = data.RootElement.EnumerateArray().Single(t => t.GetProperty("id").GetString() == "adjacent");
        var start = env.Clock.UtcNow.AddSeconds(1);
        session.Publish(timeline.GetProperty("events").EnumerateArray().Select(e => new FocusEvent(
            e.GetProperty("id").GetString()!, start.AddSeconds(e.GetProperty("start").GetInt32()),
            start.AddSeconds(e.GetProperty("end").GetInt32()), Title: e.GetProperty("title").GetString()!)).ToArray());
        Assert.Null(session.Decision.Current);
        env.Clock.Advance(TimeSpan.FromSeconds(1));
        session.Tick();
        Assert.Equal("series-1", session.Decision.Current?.Event.Id);
        env.Clock.Advance(TimeSpan.FromSeconds(60));
        session.Tick();
        Assert.Equal("series-2", session.Decision.Current?.Event.Id);
        session.Save(session.Settings with { LinkEnabled = false });
        Assert.Null(session.Decision.Current);
    }

    [Fact]
    public void KnownBoundariesApplyBeforeResumeRefresh()
    {
        using var env = new OfflineEnvironment();
        var session = Linked(env);
        var start = env.Clock.UtcNow;
        session.Publish([new("a", start, start.AddMinutes(1), Title: "#study"),
            new("b", start.AddMinutes(1), start.AddMinutes(2), Title: "#study")]);
        var order = new List<string>();
        session.Changed += () => order.Add(session.Decision.Current?.Event.Id ?? "idle");
        session.RefreshRequested += () => order.Add("refresh");
        session.SystemChanged(SystemChange.Suspend);
        env.Clock.Advance(TimeSpan.FromSeconds(61));
        session.SystemChanged(SystemChange.Resume);
        Assert.Equal(["a", "b", "refresh"], order);
        order.Clear();
        session.SystemChanged(SystemChange.Lock);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.SystemChanged(SystemChange.Unlock);
        Assert.Equal(["b", "idle", "refresh"], order);
    }

    [Fact]
    public void ClockAndZoneChangesReevaluateBeforeRefresh()
    {
        using var env = new OfflineEnvironment();
        var session = Linked(env);
        var start = env.Clock.UtcNow;
        session.Publish([new("lesson", start, start.AddHours(1), Title: "#study")]);
        var seen = new List<string>();
        session.RefreshRequested += () => seen.Add(session.Decision.Current?.Event.Id ?? "idle");
        env.Clock.UtcNow = start.ToOffset(TimeSpan.FromHours(9));
        session.SystemChanged(SystemChange.TimeZone);
        env.Clock.UtcNow = start.AddHours(1);
        session.SystemChanged(SystemChange.Clock);
        Assert.Equal(["lesson", "idle"], seen);
        Assert.Equal(TimeSpan.Zero, env.Clock.Elapsed);
    }

    private static readonly AccessTarget Pad = new(TargetKind.Application, "pad");

    private static DesktopSession Active(OfflineEnvironment env)
    {
        var session = Linked(env);
        session.Publish([new("a", env.Clock.UtcNow, env.Clock.UtcNow.AddHours(1), Title: "#study")]);
        return session;
    }

    [Fact]
    public void CompletedHoldUsesConfiguredMinutesAndExpiresDuringSleep()
    {
        using var env = new OfflineEnvironment();
        var session = Active(env);
        session.Save(session.Settings with { TemporaryAccessMinutes = 1 });
        Assert.True(session.BeginHold(Pad, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        Assert.True(session.HasGrant(Pad));
        session.SystemChanged(SystemChange.Suspend);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.SystemChanged(SystemChange.Resume);
        Assert.False(session.HasGrant(Pad));
    }

    [Theory]
    [InlineData(SystemChange.Lock)]
    [InlineData(SystemChange.Suspend)]
    [InlineData(SystemChange.Resume)]
    public void InterruptedHoldNeverCompletesOnWake(SystemChange interruption)
    {
        using var env = new OfflineEnvironment();
        var session = Active(env);
        Assert.True(session.BeginHold(Pad, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(29));
        if (interruption != SystemChange.Resume)
            session.SystemChanged(interruption);
        env.Clock.Advance(TimeSpan.FromSeconds(10));
        session.SystemChanged(SystemChange.Resume);
        Assert.False(session.HasGrant(Pad));
    }

    [Fact]
    public void WindowsInterruptTimeIsAvailableAndMonotonic()
    {
        var clock = new SystemClock();
        var before = clock.Elapsed;
        Assert.True(before > TimeSpan.Zero);
        Assert.True(clock.Elapsed >= before);
    }
}
