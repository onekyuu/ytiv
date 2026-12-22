using System.Text.Json;
using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Browser;

namespace Ytiv.Offline.Tests;

public class ManualSessionTests
{
    [Fact]
    public void LateCalendarClearsTheGrantAndResumesManualUntilItsOriginalEnd()
    {
        using var env = new OfflineEnvironment();
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        var mode = new FocusProfile("write", "写作") { Tags = ["#write"], WebsiteMode = ListMode.Allow };
        session.Save(new([mode], LinkEnabled: true));
        var browser = new BrowserSession(session, () => TimeSpan.FromMinutes(10));
        browser.Edge.Enable(true);
        void AssertDeadline(long milliseconds)
        {
            foreach (var request in new[] {
                """{"type":"sync","v":1,"incognito":false}""",
                """{"type":"sync","v":1,"incognito":false,"browser":"edge"}""" })
            {
                using var state = JsonDocument.Parse(browser.Reply(System.Text.Encoding.UTF8.GetBytes(request))!);
                Assert.Equal(milliseconds, state.RootElement.GetProperty("endMs").GetInt64());
            }
        }
        var start = env.Clock.UtcNow;
        var meeting = new FocusEvent("meeting", start.AddMinutes(1), start.AddMinutes(2), Title: "#write");
        Assert.Null(session.PlanManual(mode, null, 25));
        var target = new AccessTarget(TargetKind.Website, "video.test");
        Assert.True(session.BeginHold(target, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Publish([meeting], TimeSpan.FromMinutes(10));
        Assert.True(session.HasGrant(target));
        Assert.Equal(meeting.Start, session.Decision.NextChange);
        AssertDeadline(60000);
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        Assert.Equal("meeting", session.Decision.Current?.Event.Id);
        AssertDeadline(120000);
        session.CancelManualReservation();
        Assert.NotNull(session.Manual);
        Assert.False(session.HasGrant(target));
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        Assert.True(session.IsManual);
        Assert.False(session.HasGrant(target));
        AssertDeadline(1500000);
        env.Clock.Advance(TimeSpan.FromMinutes(9));
        session.Tick();
        Assert.True(session.IsManual);
        Assert.Equal(start.AddMinutes(25), session.Decision.NextChange);
        env.Clock.Advance(TimeSpan.FromMinutes(14));
        session.Tick();
        Assert.Null(session.Decision.Current);
    }

    [Fact]
    public void ManualWorksWithoutCalendarAndSurvivesDisconnect()
    {
        using var env = new OfflineEnvironment();
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        var mode = new FocusProfile("write", "写作") { WebsiteMode = ListMode.Allow };
        session.Save(new([mode]));
        Assert.Null(session.PlanManual(mode, null, 25));
        Assert.True(session.IsManual);
        var browser = new BrowserSession(session, () => TimeSpan.FromMinutes(1));
        using var snapshot = JsonDocument.Parse(browser.Reply(
            """{"type":"sync","v":1,"incognito":false}"""u8.ToArray())!);
        Assert.Equal(1500000, snapshot.RootElement.GetProperty("endMs").GetInt64());
        session.Save(session.Settings with { LinkEnabled = true });
        session.Save(session.Settings with { LinkEnabled = false });
        Assert.True(session.IsManual);
        Assert.True(session.RequestEnd("test"));
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.ConfirmEnd();
        Assert.Null(session.Manual);
        Assert.Null(session.Decision.Current);
    }
}
