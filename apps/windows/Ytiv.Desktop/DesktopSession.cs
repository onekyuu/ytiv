using System.IO;
using Ytiv.Core;

namespace Ytiv.Desktop;

public enum SystemChange { Lock, Unlock, Suspend, Resume, Clock, TimeZone }

public interface IClock
{
    DateTimeOffset UtcNow { get; }
    TimeSpan Elapsed { get; }
}

public sealed class DesktopSession
{
    private readonly SettingsStore store;
    public DesktopSettings Settings { get; private set; }
    public bool NeedsRecovery { get; private set; }

    public DesktopSession(SettingsStore store, IClock? clock = null)
    {
        this.store = store;
        Clock = clock ?? new SystemClock();
        try { Settings = store.Load(); }
        catch (Exception error) when (error is InvalidDataException or IOException or UnauthorizedAccessException)
        {
            Settings = new([]);
            NeedsRecovery = true;
        }
    }

    public void Recover(bool useBackup)
    {
        if (!NeedsRecovery)
            return;
        Settings = store.Recover(useBackup);
        NeedsRecovery = false;
        Recovered?.Invoke();
        Tick();
    }

    public void Save(DesktopSettings settings)
    {
        store.Save(settings);
        var previous = Settings.Calendars?.Active;
        var active = settings.Calendars?.Active;
        var sameSelection = previous?.SameSelection(active) ?? active == null;
        var changed = !sameSelection || Settings.LinkEnabled != settings.LinkEnabled;
        Settings = settings;
        if (changed || !settings.LinkEnabled)
        {
            ClearEvents();
            schedule.ResetCalendar();
        }
        if (changed) SourceChanged?.Invoke();
        EvaluateLocal();
        if (changed) PollRequested?.Invoke();
    }

    public FocusDecision Decision { get; private set; } = new(null, null);
    private FocusSchedule schedule = new();
    private IReadOnlyList<FocusEvent> events = [];
    public IClock Clock { get; }
    private static readonly TimeSpan ReminderGrace = TimeSpan.FromMinutes(5);
    private readonly HashSet<string> notifiedOccurrences = new(StringComparer.Ordinal);
    public event Action<string, string?>? FocusEnded;
    public event Action? Changed;
    internal event Action? Recovered;
    internal event Action? PollRequested;
    internal event Action? SourceChanged;

    internal bool RetainingCurrent => retainingCurrent;
    private bool retainingCurrent;
    private TimeSpan? snapshotDeadline;

    internal void RetainCurrentOnly()
    {
        retainingCurrent = true;
        events = !IsManual && Decision.Current is { } current ? [current.Event] : [];
    }

    internal void ClearEvents()
    {
        retainingCurrent = false;
        events = [];
        snapshotDeadline = null;
        // Clearing an untrusted source is never a natural completion.
        if (!IsManual) Decision = new(null, null);
    }

    public void Publish(IReadOnlyList<FocusEvent> items, TimeSpan? validUntil = null)
    {
        retainingCurrent = false;
        snapshotDeadline = validUntil;
        events = Settings.LinkEnabled ? items.ToArray() : [];
        Tick();
    }

    public FocusSession? Manual => schedule.Manual;
    public bool ManualStarted => schedule.ManualStarted;
    public string? ManualNotice => schedule.ManualNotice;
    public bool IsManual => schedule.IsManual;

    public string? PlanManual(FocusProfile profile, DateTimeOffset? start, int minutes)
    {
        var now = Clock.UtcNow;
        EvaluateLocal();
        if (Decision.Current != null && !IsManual) return "日历专注进行中，结束后可新建手动专注。";
        var error = schedule.Plan(profile, start ?? now, minutes, now, events, Settings.Profiles);
        if (error == null) EvaluateLocal();
        return error;
    }

    public void CancelManualReservation()
    {
        EvaluateLocal();
        schedule.CancelReservation();
        EvaluateLocal();
    }

    public string Status => Decision.Current is { } current ? $"{current.Profile.Name} · 剩余 {Countdown}" :
        NeedsRecovery ? "配置待恢复" : "当前空闲";

    public string Countdown
    {
        get
        {
            if (Decision.Current is not { } current)
                return "";
            var remaining = (IsManual ? current.Event.End : Decision.NextChange ?? current.Event.End) - Clock.UtcNow;
            var seconds = Math.Max(0, (long)Math.Ceiling(remaining.TotalSeconds));
            return $"{seconds / 60:00}:{seconds % 60:00}";
        }
    }

    public void Tick()
    {
        EvaluateLocal();
        PollRequested?.Invoke();
    }

    private void EvaluateLocal()
    {
        var previous = Decision.Current;
        var elapsed = Clock.Elapsed;
        var now = Clock.UtcNow;
        if (snapshotDeadline is { } deadline && elapsed >= deadline)
        {
            // After sleep, only an end reached while the snapshot was trusted can be reported.
            if (!IsManual && previous != null && now - previous.Event.End < elapsed - deadline)
                previous = null;
            ClearEvents();
        }
        Decision = schedule.Evaluate(events, Settings.Profiles, now);
        // 临时故障只允许连续延续当前实例。退出后即使回拨时钟也不能重新启动。
        if (retainingCurrent && (Decision.Current == null || IsManual)) ClearEvents();
        schedule.TemporaryAccessMinutes = Settings.TemporaryAccessMinutes;
        schedule.CompleteHold(elapsed);
        var current = Decision.Current;
        Changed?.Invoke();
        if (previous != null && previous.Event.Id != current?.Event.Id &&
            now >= previous.Event.End && now - previous.Event.End <= ReminderGrace &&
            notifiedOccurrences.Add(previous.Event.Id))
            FocusEnded?.Invoke(previous.Profile.Name, current?.Profile.Name);
    }

    public event Action? RefreshRequested;

    public void SystemChanged(SystemChange change)
    {
        if (change is SystemChange.Lock or SystemChange.Unlock or SystemChange.Suspend or SystemChange.Resume)
            CancelRequest();
        EvaluateLocal();
        if (Settings.LinkEnabled && change is not (SystemChange.Lock or SystemChange.Suspend))
            RefreshRequested?.Invoke();
    }

    public bool BeginHold(AccessTarget target, string reason) =>
        schedule.BeginHold(target, reason, Clock.Elapsed);

    public bool HasGrant(AccessTarget target) => schedule.HasGrant(target, Clock.Elapsed);
    public void CancelRequest() => schedule.CancelRequest();

    public TimeSpan? GrantDeadline(AccessTarget target) => schedule.GrantDeadline(target, Clock.Elapsed);

    public AccessTarget? PendingHold => schedule.PendingHold;
    public int SecondsLeft => (int)Math.Ceiling(schedule.RequestRemaining(Clock.Elapsed).TotalSeconds);

    public IReadOnlyCollection<AccessTarget> ActiveGrants => schedule.ActiveGrants(Clock.Elapsed);

    public bool EndRequested => schedule.EndRequested;

    public bool RequestEnd(string reason) => schedule.RequestEnd(reason, Clock.Elapsed);

    public void ConfirmEnd()
    {
        Decision = schedule.ConfirmEnd(events, Settings.Profiles, Clock.UtcNow, Clock.Elapsed);
        Changed?.Invoke();
    }
}
