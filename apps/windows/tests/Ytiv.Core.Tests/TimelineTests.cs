using System.Text.Json;
using Xunit.Abstractions;

namespace Ytiv.Core.Tests;

public class TimelineTests(ITestOutputHelper output)
{
    private static readonly DateTimeOffset Start = new(2026, 12, 20, 9, 0, 0, TimeSpan.Zero);

    [Fact]
    public void SharedTimelineDecisions()
    {
        var path = Path.Combine(AppContext.BaseDirectory, "fixtures", "focus-timelines.json");
        var timelines = JsonSerializer.Deserialize<Timeline[]>(File.ReadAllBytes(path),
            new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.CamelCase })!;
        Assert.Equal(25, timelines.Sum(t => t.Steps.Length));
        foreach (var timeline in timelines)
            Replay(timeline);
    }

    private void Replay(Timeline timeline)
    {
        var schedule = new FocusSchedule();
        var profiles = timeline.Profiles.Select(p => new FocusProfile(p.Id, p.Id)
        {
            Tags = [.. p.Tags ?? []],
            Calendars = [.. p.Calendars ?? []],
            AppIds = [.. p.BlockedApps ?? []],
            Domains = [.. p.BlockedDomains ?? []],
            ApplicationMode = ListMode.Block,
            WebsiteMode = ListMode.Block
        }).ToArray();
        var events = timeline.Events.Select(e => new FocusEvent(e.Id, Start.AddSeconds(e.Start),
            Start.AddSeconds(e.End), e.Calendar ?? "", e.Title ?? "", e.Notes ?? "")).ToArray();

        foreach (var step in timeline.Steps)
        {
            output.WriteLine($"{timeline.Id} @ {step.At}");
            if (step.EditProfile is { } profile)
            {
                var index = Array.FindIndex(profiles, p => p.Id == profile.Id);
                Assert.True(index >= 0);
                profiles[index] = profiles[index] with { AppIds = [.. profile.BlockedApps] };
            }
            if (step.EditEvent is { } item)
            {
                var index = Array.FindIndex(events, e => e.Id == item.Id);
                Assert.True(index >= 0);
                events[index] = events[index] with { End = Start.AddSeconds(item.End) };
            }

            var decision = schedule.Evaluate(events, profiles, Start.AddSeconds(step.At));
            var elapsed = TimeSpan.FromSeconds(step.At);
            switch (step.Action)
            {
                case "hold":
                    Assert.True(schedule.BeginHold(ParseTarget(step.Target!), "test", elapsed));
                    break;
                case "cancel":
                    schedule.CancelRequest();
                    break;
                case "complete":
                    Assert.True(schedule.CompleteHold(elapsed));
                    break;
                case null:
                    break;
                default:
                    throw new InvalidDataException(step.Action);
            }

            var expected = step.Expected;
            Assert.Equal(expected.Event, decision.Current?.Event.Id);
            Assert.Equal(expected.Profile, decision.Current?.Profile.Id);
            Assert.Equal(expected.Next is int next ? Start.AddSeconds(next) : null, decision.NextChange);
            if (expected.BlockedApps != null)
                Assert.Equal(expected.BlockedApps, decision.Current!.Profile.AppIds.ToArray());
            Assert.Equal(expected.Grants.Select(ParseTarget).ToHashSet(), schedule.ActiveGrants(elapsed).ToHashSet());
        }
    }

    private static AccessTarget ParseTarget(string value) => value.Split(':', 2) switch
    {
        ["app", var id] => new(TargetKind.Application, id),
        ["site", var host] => new(TargetKind.Website, host),
        _ => throw new InvalidDataException(value)
    };

    private record Timeline(string Id, Profile[] Profiles, Event[] Events, Step[] Steps);
    private record Profile(string Id, string[]? Tags, string[]? Calendars,
        string[]? BlockedApps, string[]? BlockedDomains);
    private record Event(string Id, int Start, int End, string? Calendar, string? Title, string? Notes);
    private record Step(int At, ProfileEdit? EditProfile, EventEdit? EditEvent,
        string? Action, string? Target, Expected Expected);
    private record ProfileEdit(string Id, string[] BlockedApps);
    private record EventEdit(string Id, int End);
    private record Expected(string? Event, string? Profile, int? Next, string[] Grants, string[]? BlockedApps);
}
