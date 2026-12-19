namespace Ytiv.Core;

public enum TargetKind { Application, Website }

public sealed record AccessTarget(TargetKind Kind, string Value);

public sealed partial class FocusSchedule
{
    // elapsed 来自同一单调时钟。请求不保存理由，切换会话时由 Select 清空。
    private readonly Dictionary<AccessTarget, TimeSpan> grants = [];
    private abstract record Request(TimeSpan Deadline);
    private sealed record Hold(AccessTarget Target, TimeSpan Deadline) : Request(Deadline);
    private sealed record End(TimeSpan Deadline) : Request(Deadline);
    private Request? pending;

    public int TemporaryAccessMinutes { get; set; } = 3;

    public bool BeginHold(AccessTarget target, string reason, TimeSpan elapsed)
    {
        if (current == null || string.IsNullOrWhiteSpace(reason))
            return false;
        pending = new Hold(target, elapsed + TimeSpan.FromSeconds(30));
        return true;
    }

    public bool CompleteHold(TimeSpan elapsed)
    {
        if (TemporaryAccessMinutes <= 0 || pending is not Hold hold || elapsed < hold.Deadline)
            return false;
        grants[hold.Target] = elapsed + TimeSpan.FromMinutes(TemporaryAccessMinutes);
        pending = null;
        return true;
    }

    public bool HasGrant(AccessTarget target, TimeSpan elapsed) =>
        grants.TryGetValue(target, out var deadline) && elapsed < deadline;

    public TimeSpan? GrantDeadline(AccessTarget target, TimeSpan elapsed) =>
        HasGrant(target, elapsed) ? grants[target] : null;

    public void CancelRequest() => pending = null;

    public bool RequestEnd(string reason, TimeSpan elapsed)
    {
        if (current == null || string.IsNullOrWhiteSpace(reason))
            return false;
        pending = new End(elapsed + TimeSpan.FromSeconds(60));
        return true;
    }

    public FocusDecision ConfirmEnd(IReadOnlyList<FocusEvent> events,
        IReadOnlyList<FocusProfile> profiles, DateTimeOffset now, TimeSpan elapsed)
    {
        var decision = Evaluate(events, profiles, now);
        if (decision.Current == null || pending is not End end || elapsed < end.Deadline)
            return decision;

        skipped.Add(decision.Current.Event.Id);
        return Evaluate(events, profiles, now);
    }

    public IReadOnlyCollection<AccessTarget> ActiveGrants(TimeSpan elapsed) =>
        grants.Keys.Where(target => HasGrant(target, elapsed)).ToArray();

    public AccessTarget? PendingHold => (pending as Hold)?.Target;

    public TimeSpan RequestRemaining(TimeSpan elapsed) =>
        pending != null && pending.Deadline > elapsed ? pending.Deadline - elapsed : TimeSpan.Zero;

    public bool EndRequested => pending is End;
}
