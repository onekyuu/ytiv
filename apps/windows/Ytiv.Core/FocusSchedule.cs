namespace Ytiv.Core;

public sealed record FocusEvent(string Id, DateTimeOffset Start, DateTimeOffset End,
    string Calendar = "", string Title = "", string Notes = "",
    bool IsAllDay = false, bool IsCancelled = false);

public sealed record FocusSession(FocusEvent Event, FocusProfile Profile);

public sealed record FocusDecision(FocusSession? Current, DateTimeOffset? NextChange);

public sealed partial class FocusSchedule
{
    private readonly HashSet<string> skipped = new(StringComparer.Ordinal);
    private Dictionary<string, Candidate> snapshots = new();
    private FocusSession? current;

    // 每次传入完整的当前和未来日程。每次重复必须使用独立的稳定实例键。
    public FocusDecision Evaluate(IEnumerable<FocusEvent> events,
        IReadOnlyList<FocusProfile> profiles, DateTimeOffset now)
    {
        var enabled = profiles.Where(p => p.IsEnabled && p.IsReadable).ToArray();
        UpdateManual(enabled, now);
        var retained = new Dictionary<string, Candidate>();
        var candidates = new List<Candidate>();
        foreach (var item in events)
        {
            if (skipped.Contains(item.Id) || item.IsCancelled || item.IsAllDay ||
                item.Start >= item.End || item.End <= now)
                continue;

            var previous = item.Start <= now ? snapshots.GetValueOrDefault(item.Id) : null;
            var candidate = Match(item, enabled, previous);
            if (candidate == null)
                continue;

            // 被其他日程覆盖的实例继续沿用快照，尚未胜出的实例不提前冻结。
            candidates.Add(candidate);
            if (previous != null)
                retained[item.Id] = candidate;
        }

        snapshots = retained;
        var ranked = candidates.OrderByDescending(c => c.Tagged)
            .ThenByDescending(c => c.Event.Start)
            .ThenBy(c => c.Order)
            .ThenBy(c => c.Event.Id, StringComparer.Ordinal);
        // 只有排在当前胜者之前的未来实例，才会在当前结束前抢占它。
        DateTimeOffset? next = null;
        foreach (var candidate in ranked)
        {
            var item = candidate.Event;
            if (item.Start <= now)
            {
                if (next == null || item.End < next)
                    next = item.End;
                snapshots[item.Id] = candidate;
                return Select(new(item, candidate.Profile), next);
            }
            if (next == null || item.Start < next)
                next = item.Start;
        }
        if (Manual is { } plan)
        {
            if (plan.Event.Start <= now)
            {
                ManualStarted = true;
                return Select(plan, next == null || plan.Event.End < next ? plan.Event.End : next);
            }
            if (next == null || plan.Event.Start < next) next = plan.Event.Start;
        }
        return Select(null, next);
    }

    private sealed record Candidate(FocusEvent Event, FocusProfile Profile, bool Tagged, int Order,
        HashSet<string> Tags);

    private static Candidate? Match(FocusEvent item, FocusProfile[] enabled, Candidate? previous)
    {
        var tags = ExtractTags(item.Title + " " + item.Notes);
        if (previous != null && previous.Event.Calendar == item.Calendar && previous.Tags.SetEquals(tags))
            return previous with { Event = item };

        int index = Array.FindIndex(enabled, p => p.Tags.Any(tag => tags.Contains(tag.Normalize())));
        bool tagged = index >= 0;
        if (!tagged)
            index = Array.FindIndex(enabled, p => p.Calendars.Contains(item.Calendar));
        if (index < 0)
            return null;

        var profile = enabled[index];
        if (previous?.Profile.Id == profile.Id)
            profile = previous.Profile;
        return new(item, profile, tagged, index, tags);
    }

    private static HashSet<string> ExtractTags(string text)
    {
        var tags = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var start = 0;
        for (var i = 0; i <= text.Length; i++)
        {
            if (i < text.Length && !FocusProfile.IsTagSeparator(text[i]))
                continue;
            if (start < i && text[start] == '#')
                tags.Add(text[start..i].Normalize());
            start = i + 1;
        }
        return tags;
    }

    private FocusDecision Select(FocusSession? session, DateTimeOffset? next)
    {
        if (current?.Event.Id != session?.Event.Id || current?.Profile.Id != session?.Profile.Id)
        {
            CancelRequest();
            grants.Clear();
        }
        current = session;
        return new(session, next);
    }
}
