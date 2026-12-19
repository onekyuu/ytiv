namespace Ytiv.Core.Tests;

public class ScheduleTests
{
    private static readonly DateTimeOffset Start = new(2026, 12, 20, 9, 0, 0, TimeSpan.Zero);
    private static readonly FocusEvent Lesson = new("lesson", Start, Start.AddHours(2), "学习");
    private static readonly FocusProfile Study = new("study", "学习") { Calendars = ["学习"] };
    private readonly FocusSchedule schedule = new();

    [Fact]
    public void OnlyConfiguredEnabledProfilesCanWin()
    {
        FocusProfile[] profiles = [
            Study with { Id = "disabled", IsEnabled = false },
            new("empty", "学习"),
            Study
        ];
        var decision = schedule.Evaluate([Lesson], profiles, Start);
        Assert.Equal("study", decision.Current?.Profile.Id);
        Assert.Null(new FocusSchedule().Evaluate([Lesson], profiles[..2], Start).Current);
    }

    [Fact]
    public void InvalidProfileIsExcluded()
    {
        var broken = Study with { Id = "invalid", Tags = ["#bad tag"] };
        var current = schedule.Evaluate([Lesson], [broken, Study], Start).Current;
        Assert.Equal("study", current?.Profile.Id);
    }

    [Fact]
    public void FullTitleTagBeatsCalendar()
    {
        var interview = new FocusProfile("jp", "面试") { Tags = ["#jp"] };
        var tagged = Lesson with { Title = "模拟（#JP）" };
        var decision = schedule.Evaluate([tagged], [Study, interview], Start);
        Assert.Equal("jp", decision.Current?.Profile.Id);
    }

    [Fact]
    public void NotesMatchWholeTagsOnly()
    {
        var interview = new FocusProfile("jp", "面试") { Tags = ["#jp"] };
        var partial = Lesson with { Title = "#japanese #jp-extra 前#jp", Notes = "#jp_2" };
        var exact = Lesson with { Id = "oral", Notes = "练习，#JP\t" };
        FocusProfile[] profiles = [Study, interview];
        Assert.Equal("study", schedule.Evaluate([partial], profiles, Start).Current?.Profile.Id);
        Assert.Equal("jp", schedule.Evaluate([exact], profiles, Start).Current?.Profile.Id);
    }

    [Fact]
    public void OnlyOngoingTimedEventsParticipate()
    {
        FocusEvent[] ignored = [
            Lesson with { Id = "cancelled", IsCancelled = true },
            Lesson with { Id = "all-day", IsAllDay = true },
            Lesson with { Id = "empty", End = Start },
            Lesson with { Id = "ended", Start = Start.AddHours(-1), End = Start },
            Lesson with { Id = "future", Start = Start.AddMinutes(1) }
        ];
        Assert.Null(schedule.Evaluate(ignored, [Study], Start).Current);
        Assert.Equal("lesson", schedule.Evaluate([Lesson], [Study], Start).Current?.Event.Id);
    }

    [Fact]
    public void OverlapWinnerIsIndependentOfInputOrder()
    {
        var first = new FocusProfile("first", "首选") { Tags = ["#a"] };
        var second = new FocusProfile("second", "次选") { Tags = ["#b"] };
        FocusProfile[] profiles = [Study, first, second];
        var now = Start.AddMinutes(30);
        FocusEvent[] events = [
            Lesson with { Id = "calendar", Start = now },
            Lesson with { Id = "early", Title = "#a" },
            Lesson with { Id = "a", Title = "#b", Start = Start.AddMinutes(10) },
            Lesson with { Id = "c", Title = "#a", Start = Start.AddMinutes(10) },
            Lesson with { Id = "b", Title = "#a", Start = Start.AddMinutes(10) }
        ];
        Assert.Equal("b", schedule.Evaluate(events, profiles, now).Current?.Event.Id);
        Assert.Equal("b", new FocusSchedule().Evaluate(events.Reverse(), profiles, now).Current?.Event.Id);
    }

    [Fact]
    public void NextChangeSkipsHiddenBoundariesAndIncludesAdjacentInstances()
    {
        var tagged = new FocusProfile("jp", "面试") { Tags = ["#jp"] };
        var oral = Lesson with { Id = "oral", Title = "#jp", Start = Start.AddMinutes(30), End = Start.AddHours(1) };
        var hidden = Lesson with { Id = "hidden", Start = Start.AddMinutes(40), End = Start.AddMinutes(50) };
        var next = Lesson with { Id = "next", Start = Lesson.End, End = Lesson.End.AddHours(1) };
        var invalid = Lesson with { Id = "invalid", Start = Start.AddMinutes(5), End = Start.AddMinutes(4) };
        FocusDecision At(DateTimeOffset time) =>
            schedule.Evaluate([invalid, Lesson, oral, hidden, next], [Study, tagged], time);

        Assert.Equal(Start, At(Start.AddMinutes(-1)).NextChange);
        Assert.Equal(oral.Start, At(Start).NextChange);
        Assert.Equal(oral.End, At(oral.Start).NextChange);
        Assert.Equal(next.Start, At(oral.End).NextChange);
        Assert.Equal("next", At(Lesson.End).Current?.Event.Id);
        Assert.Null(At(next.End).NextChange);
    }

    [Fact]
    public void ExtendedInterviewKeepsOriginalListThenResumesStudy()
    {
        var profile = new FocusProfile("jp", "面试") { Tags = ["#jp"], AppIds = ["pad"] };
        var oral = Lesson with { Id = "oral", Notes = "#JP", Start = Start.AddMinutes(30), End = Start.AddHours(1) };
        FocusDecision At(int minutes) => schedule.Evaluate([Lesson, oral], [Study, profile], Start.AddMinutes(minutes));

        Assert.Equal("jp", At(30).Current?.Profile.Id);
        profile = profile with { AppIds = ["player"] };
        oral = oral with { End = Start.AddMinutes(75) };
        var edited = At(45);
        Assert.Equal("pad", Assert.Single(edited.Current!.Profile.AppIds));
        Assert.Equal(Start.AddMinutes(75), edited.NextChange);
        Assert.Equal("study", At(75).Current?.Profile.Id);
    }

    [Fact]
    public void CoveredSnapshotSurvivesUntilOccurrenceIsRemoved()
    {
        var original = Study with { AppIds = ["pad"] };
        var edited = Study with { AppIds = ["player"] };
        var other = Lesson with { Id = "later", Start = Start.AddMinutes(1), End = Start.AddMinutes(2) };
        schedule.Evaluate([Lesson], [original], Start);
        Assert.Equal("later", schedule.Evaluate([Lesson, other], [edited], other.Start).Current?.Event.Id);
        var resumed = schedule.Evaluate([Lesson], [edited], other.End);
        Assert.Equal("pad", Assert.Single(resumed.Current!.Profile.AppIds));
        schedule.Evaluate([], [edited], other.End);
        var returned = schedule.Evaluate([Lesson], [edited], other.End);
        Assert.Equal("player", Assert.Single(returned.Current!.Profile.AppIds));
    }

    [Fact]
    public void RetaggingSelectsANewModeButUnrelatedTagsPreserveTheList()
    {
        var original = Study with { AppIds = ["pad"] };
        var edited = Study with { AppIds = ["player"] };
        var interview = new FocusProfile("jp", "面试") { Tags = ["#jp"] };
        schedule.Evaluate([Lesson], [original], Start);
        FocusDecision WithNotes(string notes) =>
            schedule.Evaluate([Lesson with { Notes = notes }], [edited, interview], Start);
        Assert.Equal("pad", Assert.Single(WithNotes("#other").Current!.Profile.AppIds));
        Assert.Equal("jp", WithNotes("#jp").Current?.Profile.Id);
        Assert.Null(schedule.Evaluate([Lesson with { Calendar = "未配置" }], [edited], Start).Current);
    }
}
