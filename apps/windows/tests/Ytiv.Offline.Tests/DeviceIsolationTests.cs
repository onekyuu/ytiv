using Ytiv.Core;

namespace Ytiv.Offline.Tests;

public sealed partial class CloudTests
{
    [Fact]
    public async Task TwoIsolatedDevicesWithTheSameCalendar()
    {
        using var desk = new OfflineEnvironment();
        using var laptop = new OfflineEnvironment();
        using var feedA = new Feed();
        using var feedB = new Feed();
        var (first, sourceA) = Linked(desk, feedA);
        var (second, sourceB) = Linked(laptop, feedB);
        var profile = Assert.Single(second.Settings.Profiles);
        second.Save(second.Settings with { Profiles = [profile with { AppIds = ["browser"] }] });
        await Task.WhenAll(sourceA.Start(), sourceB.Start());
        Assert.Single(feedA.Calls);
        Assert.Single(feedB.Calls);
        var a = first.Decision.Current!;
        var b = second.Decision.Current!;
        Assert.Equal(a.Event.Start, b.Event.Start);
        Assert.Equal(a.Event.End, b.Event.End);
        Assert.Equal(a.Profile.Id, b.Profile.Id);
        Assert.False(a.Profile.Permits("pad"));
        Assert.True(b.Profile.Permits("pad"));
        Assert.False(b.Profile.Permits("browser"));
        Assert.True(a.Profile.Permits("browser"));
        var pad = new AccessTarget(TargetKind.Application, "pad");
        Assert.True(first.BeginHold(pad, "test"));
        void Advance(int seconds)
        {
            desk.Clock.Advance(TimeSpan.FromSeconds(seconds));
            laptop.Clock.Advance(TimeSpan.FromSeconds(seconds));
            first.Tick();
            second.Tick();
        }
        Advance(30);
        Assert.True(first.HasGrant(pad));
        Assert.False(second.HasGrant(pad));
        Assert.True(first.RequestEnd("test"));
        Advance(60);
        first.ConfirmEnd();
        await Task.WhenAll(sourceA.Refresh(), sourceB.Refresh());
        Assert.Null(first.Decision.Current);
        Assert.Equal(b.Event.Id, second.Decision.Current?.Event.Id);
        Assert.False(second.Decision.Current!.Profile.Permits("browser"));
        Assert.Empty(second.ActiveGrants);
    }
}
