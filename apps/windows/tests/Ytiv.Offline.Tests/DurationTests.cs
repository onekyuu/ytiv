using Ytiv.Core;
using Ytiv.Desktop;

namespace Ytiv.Offline.Tests;

public sealed class DurationFactAttribute : FactAttribute
{
    public DurationFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("YTIV_DURATION_TESTS") != "1")
            Skip = "需显式启用 YTIV_DURATION_TESTS=1，使用真实时钟约 272 秒";
    }
}

public class DurationTests
{
    [DurationFact]
    public async Task SystemClockGrantAndEarlyEnd()
    {
        using var env = new OfflineEnvironment();
        var session = new DesktopSession(new SettingsStore(env.Config.FullName));
        session.Save(new([new FocusProfile("study", "学习") { Tags = ["#jp"],
            AppIds = ["pad"], ApplicationMode = ListMode.Block }], LinkEnabled: true));
        var start = session.Clock.UtcNow;
        session.Publish([new("one", start, start.AddMinutes(10), Title: "#JP")]);
        var target = new AccessTarget(TargetKind.Application, "pad");
        Assert.True(session.BeginHold(target, "test"));
        await Task.Delay(TimeSpan.FromSeconds(30.5));
        session.Tick();
        Assert.True(session.HasGrant(target));
        await Task.Delay(TimeSpan.FromSeconds(180.5));
        session.Tick();
        Assert.False(session.HasGrant(target));
        Assert.True(session.RequestEnd("test"));
        session.ConfirmEnd();
        Assert.NotNull(session.Decision.Current);
        await Task.Delay(TimeSpan.FromSeconds(60.5));
        session.Tick();
        Assert.NotNull(session.Decision.Current);
        session.ConfirmEnd();
        Assert.Null(session.Decision.Current);
    }
}
