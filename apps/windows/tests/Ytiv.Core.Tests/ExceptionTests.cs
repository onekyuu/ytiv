namespace Ytiv.Core.Tests;

public class ExceptionTests
{
    private static readonly DateTimeOffset Start = DateTimeOffset.UnixEpoch;
    private static readonly FocusEvent Lesson = new("series-1", Start, Start.AddHours(1), "学习");
    private static readonly FocusProfile Study = new("study", "学习") { Calendars = ["学习"] };
    private static readonly AccessTarget Pad = new(TargetKind.Application, "pad");
    private readonly FocusSchedule schedule = new();

    public ExceptionTests() => schedule.Evaluate([Lesson], [Study], Start);

    private static TimeSpan At(int seconds) => TimeSpan.FromSeconds(seconds);

    [Fact]
    public void HoldRequiresANonblankReason()
    {
        Assert.False(schedule.BeginHold(Pad, " \t\n", At(0)));
        Assert.True(schedule.BeginHold(Pad, "test", At(1)));
    }

    [Fact]
    public void ThirtySecondsGrantsOnlyTheExactTarget()
    {
        var site = new AccessTarget(TargetKind.Website, "example.org");
        schedule.BeginHold(site, "test", At(2));
        Assert.False(schedule.CompleteHold(At(31)));
        Assert.False(schedule.HasGrant(site, At(31)));
        Assert.True(schedule.CompleteHold(At(32)));
        Assert.True(schedule.HasGrant(site, At(32)));
        Assert.False(schedule.HasGrant(site with { Value = "sub.example.org" }, At(32)));
        Assert.False(schedule.HasGrant(site with { Kind = TargetKind.Application }, At(32)));
        Assert.False(schedule.CompleteHold(At(33)));
    }

    [Fact]
    public void CancellingAtTwentyNineSecondsResetsTheHold()
    {
        schedule.BeginHold(Pad, "test", At(0));
        Assert.False(schedule.CompleteHold(At(29)));
        schedule.CancelRequest();
        Assert.False(schedule.CompleteHold(At(30)));
        schedule.BeginHold(Pad, "test", At(31));
        Assert.False(schedule.CompleteHold(At(60)));
        Assert.True(schedule.CompleteHold(At(61)));
    }

    [Fact]
    public void DefaultGrantExpiresThreeMinutesAfterActualCompletion()
    {
        schedule.BeginHold(Pad, "test", At(0));
        schedule.CompleteHold(At(35));
        Assert.True(schedule.HasGrant(Pad, At(214)));
        Assert.False(schedule.HasGrant(Pad, At(215)));
    }

    [Fact]
    public void CustomDurationAppliesToNewGrants()
    {
        var custom = new FocusSchedule { TemporaryAccessMinutes = 1 };
        custom.Evaluate([Lesson], [Study], Start);
        custom.BeginHold(Pad, "test", At(0));
        custom.CompleteHold(At(30));
        Assert.True(custom.HasGrant(Pad, At(89)));
        Assert.False(custom.HasGrant(Pad, At(90)));
    }

    [Fact]
    public void AdjacentOccurrenceClearsGrantAndPendingHold()
    {
        var next = Lesson with { Id = "series-2", Start = Lesson.End, End = Lesson.End.AddHours(1) };
        schedule.BeginHold(Pad, "test", At(3540));
        schedule.CompleteHold(At(3570));
        schedule.BeginHold(new(TargetKind.Application, "other"), "test", At(3580));
        schedule.Evaluate([Lesson, next], [Study], Lesson.End.AddSeconds(-1));
        Assert.True(schedule.HasGrant(Pad, At(3599)));
        schedule.Evaluate([Lesson, next], [Study], Lesson.End);
        Assert.False(schedule.HasGrant(Pad, At(3600)));
        Assert.False(schedule.CompleteHold(At(3610)));
    }

    [Fact]
    public void ProfileChangeOnSameEventClearsExceptions()
    {
        schedule.BeginHold(Pad, "test", At(0));
        schedule.CompleteHold(At(30));
        schedule.BeginHold(Pad, "test", At(35));
        var interview = new FocusProfile("jp", "面试") { Tags = ["#jp"] };
        var edited = Lesson with { Notes = "#jp" };
        schedule.Evaluate([edited], [Study, interview], Start.AddSeconds(40));
        Assert.False(schedule.HasGrant(Pad, At(40)));
        Assert.False(schedule.CompleteHold(At(65)));
    }

    [Fact]
    public void IdleCalendarCannotStartAHold()
    {
        schedule.Evaluate([], [Study], Lesson.End);
        Assert.False(schedule.BeginHold(Pad, "test", At(3600)));
    }

    [Fact]
    public void EndRequiresCurrentSessionAndReason()
    {
        Assert.False(schedule.RequestEnd("   ", At(0)));
        Assert.True(schedule.RequestEnd("test", At(0)));
        schedule.Evaluate([], [Study], Start);
        Assert.False(schedule.RequestEnd("test", At(1)));
    }

    [Fact]
    public void EndWaitsSixtySecondsAndRequiresManualConfirmation()
    {
        schedule.RequestEnd("test", At(5));
        var early = schedule.ConfirmEnd([Lesson], [Study], Start.AddSeconds(64), At(64));
        Assert.NotNull(early.Current);
        Assert.NotNull(schedule.Evaluate([Lesson], [Study], Start.AddSeconds(65)).Current);
        var confirmed = schedule.ConfirmEnd([Lesson], [Study], Start.AddSeconds(65), At(65));
        Assert.Null(confirmed.Current);
    }

    [Fact]
    public void EndSkipsOnlyThisOccurrenceAcrossRefreshes()
    {
        var fallback = Lesson with { Id = "fallback", Start = Start.AddMinutes(-5) };
        var next = Lesson with { Id = "series-2", Start = Lesson.End, End = Lesson.End.AddHours(1) };
        FocusEvent[] events = [Lesson, fallback, next];
        schedule.RequestEnd("test", At(0));
        var result = schedule.ConfirmEnd(events, [Study], Start.AddSeconds(60), At(60));
        Assert.Equal("fallback", result.Current?.Event.Id);
        Assert.Equal("fallback", schedule.Evaluate(events, [Study], Start.AddSeconds(70)).Current?.Event.Id);
        Assert.Equal("series-2", schedule.Evaluate(events, [Study], next.Start).Current?.Event.Id);
    }

    [Fact]
    public void CancelOrSwitchDuringWaitCannotEndTheNextSession()
    {
        schedule.RequestEnd("test", At(0));
        schedule.CancelRequest();
        Assert.NotNull(schedule.ConfirmEnd([Lesson], [Study], Start.AddSeconds(60), At(60)).Current);
        schedule.RequestEnd("test", At(61));
        var replacement = Lesson with { Id = "next", Start = Start.AddSeconds(80) };
        var result = schedule.ConfirmEnd([Lesson, replacement], [Study], Start.AddSeconds(121), At(121));
        Assert.Equal("next", result.Current?.Event.Id);
        Assert.Equal("series-1", schedule.Evaluate([Lesson], [Study], Start.AddSeconds(122)).Current?.Event.Id);
    }

    [Fact]
    public void ActiveGrantsReportOnlyUnexpiredTargets()
    {
        var site = new AccessTarget(TargetKind.Website, "example.org");
        schedule.BeginHold(Pad, "test", At(0));
        schedule.CompleteHold(At(30));
        schedule.BeginHold(site, "test", At(30));
        schedule.CompleteHold(At(60));
        Assert.Equal(2, schedule.ActiveGrants(At(209)).Count);
        Assert.Equal(site, Assert.Single(schedule.ActiveGrants(At(210))));
        Assert.Empty(schedule.ActiveGrants(At(240)));
    }
}
