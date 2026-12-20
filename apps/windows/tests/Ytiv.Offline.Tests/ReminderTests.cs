using System.Text.Json;
using System.Xml.Linq;
using Ytiv.Core;
using Ytiv.Desktop;

namespace Ytiv.Offline.Tests;

public class ReminderTests
{
    private sealed record Sample(string Id, int At, string? Next, string[] Expected);

    private static DesktopSession Linked(OfflineEnvironment env)
    {
        var store = new SettingsStore(env.Config.FullName);
        store.Save(new([new FocusProfile("study", "学习") { Calendars = ["学习"] },
            new FocusProfile("practice", "练习") { Calendars = ["练习"] }], LinkEnabled: true));
        return new DesktopSession(store, env.Clock);
    }

    [Fact]
    public void SharedReminderTimeline()
    {
        var path = Path.Combine(AppContext.BaseDirectory, "fixtures", "focus-reminders.json");
        var cases = JsonSerializer.Deserialize<Sample[]>(File.ReadAllBytes(path),
            new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.CamelCase })!;
        Assert.Equal(7, cases.Length);
        foreach (var sample in cases)
        {
            using var env = new OfflineEnvironment();
            var session = Linked(env);
            var start = env.Clock.UtcNow;
            var now = start.AddSeconds(sample.At);
            var items = new List<FocusEvent> { new("a", start, start.AddMinutes(1), "学习") };
            if (sample.Next != null) items.Add(new("b", now, now.AddMinutes(1), sample.Next));
            var messages = new List<string>();
            session.FocusEnded += (name, next) =>
            {
                messages.Add(name);
                if (next != null) messages.Add(next);
            };
            session.Publish(items);
            Assert.Empty(messages);
            env.Clock.Advance(TimeSpan.FromSeconds(sample.At));
            session.SystemChanged(SystemChange.Resume);
            session.Tick();
            Assert.Equal(sample.Expected, messages);
        }
    }

    [Fact]
    public void LegacyPreferencesAndSilentToast()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        File.WriteAllText(store.FilePath, """{"Version":1,"Profiles":[]}""");
        var settings = store.Load();
        var notice = FocusNotification.ForCompletion(settings, "学习", "练习");
        Assert.NotNull(notice);
        Assert.True(notice.Sound);
        Assert.Equal("「学习」已结束，已进入「练习」。", notice.Body);
        Assert.Equal("上一项已完成，继续「学习」。",
            FocusNotification.ForCompletion(settings, "学习", "学习")?.Body);
        store.Save(settings with { NotificationSound = false, SwitchNotifications = false });
        settings = store.Load();
        Assert.Null(FocusNotification.ForCompletion(settings, "学习", "练习"));
        var silent = FocusNotification.ForCompletion(settings, "A & <B>", null);
        Assert.NotNull(silent);
        var xml = XElement.Parse(silent.ToXml());
        Assert.Equal("true", xml.Element("audio")?.Attribute("silent")?.Value);
        Assert.Equal(["专注结束", "「A & <B>」已完成，休息一下吧。"],
            xml.Descendants("text").Select(text => text.Value));
        store.Save(settings with { EndNotifications = false });
        Assert.Null(FocusNotification.ForCompletion(store.Load(), "学习", null));
    }

    [Fact]
    public void EditsCancellationAndRollbackDoNotDuplicateCompletion()
    {
        using var env = new OfflineEnvironment();
        var session = Linked(env);
        var start = env.Clock.UtcNow;
        var item = new FocusEvent("item", start, start.AddMinutes(1), "学习");
        var notices = new List<string>();
        session.FocusEnded += (name, _) => notices.Add(name);
        session.Publish([item]);
        session.Publish([item with { IsCancelled = true }]);
        session.Publish([item with { End = start.AddMinutes(2) }]);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        Assert.Empty(notices);
        env.Clock.Advance(TimeSpan.FromMinutes(1));
        session.Tick();
        env.Clock.UtcNow = start;
        session.Tick();
        env.Clock.Advance(TimeSpan.FromMinutes(2));
        session.Tick();
        Assert.Equal(["学习"], notices);
    }

    [Theory]
    [InlineData(9, 1)]
    [InlineData(10, 1)]
    [InlineData(11, 0)]
    public void WakeOnlyReportsEndsCoveredByLastSnapshot(int duration, int expected)
    {
        using var env = new OfflineEnvironment();
        var session = Linked(env);
        var start = env.Clock.UtcNow;
        var notices = 0;
        session.FocusEnded += (_, _) => notices++;
        session.Publish([new("item", start, start.AddMinutes(duration), "学习"),
            new("stale", start.AddMinutes(12), start.AddMinutes(20), "练习")],
            validUntil: TimeSpan.FromMinutes(10));
        env.Clock.Advance(TimeSpan.FromMinutes(12));
        session.SystemChanged(SystemChange.Resume);
        Assert.Equal(expected, notices);
        Assert.Null(session.Decision.Current);
    }
}
