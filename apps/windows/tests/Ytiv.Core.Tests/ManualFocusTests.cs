namespace Ytiv.Core.Tests;

public class ManualFocusTests
{
    private readonly DateTimeOffset now = DateTimeOffset.UnixEpoch;
    private readonly FocusProfile mode = new("write", "写作");

    [Fact]
    public void ConflictsAndLateCalendar()
    {
        var work = new FocusProfile("work", "工作") { Tags = ["#work"] };
        FocusProfile[] profiles = [mode, work];
        var item = new FocusEvent("work", now.AddMinutes(120), now.AddMinutes(180), Title: "#work");
        using var cases = System.Text.Json.JsonDocument.Parse(File.ReadAllText(
            Path.Combine(AppContext.BaseDirectory, "fixtures", "manual-focus.json")));
        foreach (var row in cases.RootElement.EnumerateArray())
        {
            var schedule = new FocusSchedule();
            var start = now.AddMinutes(row.GetProperty("start").GetInt32());
            var problem = schedule.Plan(mode, start, row.GetProperty("minutes").GetInt32(), now, [item], profiles);
            Assert.Equal(row.GetProperty("conflict").GetBoolean(), problem != null);
            Assert.Equal(problem != null, schedule.Manual == null);
        }
        var overnight = new FocusSchedule();
        var midnight = now.AddDays(1);
        Assert.Null(overnight.Plan(mode, midnight.AddMinutes(-10), 30, now, [], profiles));
        Assert.Equal(midnight.AddMinutes(20), overnight.Evaluate([], profiles, midnight).Current?.Event.End);
        var s = new FocusSchedule();
        Assert.NotNull(s.Plan(mode, now.AddMinutes(200), 5, item.Start, [item], profiles));
        Assert.Null(s.Plan(mode, now.AddHours(1), 180, now, [item with { Title = "普通" }], profiles));
        var first = s.Evaluate([item], profiles, now.AddHours(1));
        Assert.Equal(mode, first.Current?.Profile);
        Assert.Equal(item.Start, first.NextChange);
        Assert.Equal(work, s.Evaluate([item], profiles, item.Start).Current?.Profile);
        Assert.Equal(mode, s.Evaluate([], [], item.End).Current?.Profile);
        Assert.Null(s.Evaluate([], [], now.AddHours(4)).Current);
    }

    [Fact]
    public void FullyCoveredAndDisabledReservation()
    {
        var profile = mode with { Tags = ["#work"] };
        var schedule = new FocusSchedule();
        var start = now.AddMinutes(1);
        var item = new FocusEvent("work", now, now.AddMinutes(3), Title: "#work");
        Assert.Null(schedule.Plan(profile, start, 1, now, [], [profile]));
        Assert.Equal("work", schedule.Evaluate([item], [profile], start).Current?.Event.Id);
        Assert.False(schedule.ManualStarted);
        Assert.Null(schedule.Evaluate([], [profile], item.End).Current);
        Assert.Null(schedule.Manual);
        Assert.Null(schedule.Plan(profile, start, 1, now, [], [profile]));
        Assert.Null(schedule.Evaluate([], [profile with { IsEnabled = false }], now).Current);
        Assert.NotNull(schedule.ManualNotice);
        Assert.Null(schedule.Manual);
        Assert.NotNull(schedule.Plan(profile, DateTimeOffset.MaxValue, 1, now, [], [profile]));
    }

    [Fact]
    public void CreateAndCancel()
    {
        var schedule = new FocusSchedule();
        Assert.NotNull(schedule.Plan(mode, now, 0, now, [], [mode]));
        Assert.Null(schedule.Plan(mode, now.AddMinutes(1), 30, now, [], [mode]));
        Assert.NotNull(schedule.Plan(mode, now, 1, now, [], [mode]));
        schedule.CancelReservation();
        Assert.Null(schedule.Manual);
        Assert.Null(schedule.Plan(mode, now, 25, now, [], [mode]));
        Assert.Equal(mode, schedule.Evaluate([], [mode], now).Current?.Profile);
        schedule.CancelReservation();
        Assert.NotNull(schedule.Manual);
        Assert.Null(schedule.Evaluate([], [mode], now.AddMinutes(25)).Current);
        Assert.Null(schedule.Manual);
    }
}
