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
            schedule = new();
            Decision = new(null, null);
        }
        if (changed) SourceChanged?.Invoke();
        EvaluateLocal();
        if (changed) PollRequested?.Invoke();
    }

    public FocusDecision Decision { get; private set; } = new(null, null);
    private FocusSchedule schedule = new();
    private IReadOnlyList<FocusEvent> events = [];
    public IClock Clock { get; }
    public event Action? Changed;
    internal event Action? Recovered;
    internal event Action? BeforeTick;
    internal event Action? PollRequested;
    internal event Action? SourceChanged;

    private bool retainingCurrent;

    internal void RetainCurrentOnly()
    {
        retainingCurrent = true;
        events = Decision.Current is { } current ? [current.Event] : [];
    }

    internal void ClearEvents()
    {
        retainingCurrent = false;
        events = [];
    }

    public void Publish(IReadOnlyList<FocusEvent> items)
    {
        retainingCurrent = false;
        events = Settings.LinkEnabled ? items.ToArray() : [];
        Tick();
    }

    public string Status
    {
        get
        {
            if (Decision.Current is not { } current)
                return NeedsRecovery ? "配置待恢复" : "当前空闲";
            var remaining = (Decision.NextChange ?? current.Event.End) - Clock.UtcNow;
            var seconds = Math.Max(0, (long)Math.Ceiling(remaining.TotalSeconds));
            return $"{current.Profile.Name} · 剩余 {seconds / 60:00}:{seconds % 60:00}";
        }
    }

    public void Tick()
    {
        EvaluateLocal();
        PollRequested?.Invoke();
    }

    private void EvaluateLocal()
    {
        BeforeTick?.Invoke();
        Decision = schedule.Evaluate(events, Settings.Profiles, Clock.UtcNow);
        // 临时故障只允许连续延续当前实例。退出后即使回拨时钟也不能重新启动。
        if (retainingCurrent && Decision.Current == null) ClearEvents();
        schedule.TemporaryAccessMinutes = Settings.TemporaryAccessMinutes;
        schedule.CompleteHold(Clock.Elapsed);
        Changed?.Invoke();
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
