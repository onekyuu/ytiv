using System.Runtime.InteropServices;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Ytiv.Desktop;

public sealed class SystemClock : IClock
{
    [DllImport("api-ms-win-core-realtime-l1-1-1.dll")]
    private static extern void QueryInterruptTime(out ulong ticks);

    public DateTimeOffset UtcNow => DateTimeOffset.UtcNow;
    public TimeSpan Elapsed
    {
        get
        {
            QueryInterruptTime(out var ticks);
            return TimeSpan.FromTicks(checked((long)ticks));
        }
    }
}

internal sealed class SystemMonitor : IDisposable
{
    private readonly Dispatcher dispatcher;
    private readonly DesktopSession session;
    private string zone = TimeZoneInfo.Local.Id;
    private bool disposed;

    public SystemMonitor(Dispatcher dispatcher, DesktopSession session)
    {
        this.dispatcher = dispatcher;
        this.session = session;
        SystemEvents.SessionSwitch += Switch;
        SystemEvents.PowerModeChanged += Power;
        SystemEvents.TimeChanged += Time;
        SystemEvents.UserPreferenceChanged += Preference;
    }

    private void Switch(object sender, SessionSwitchEventArgs e)
    {
        if (e.Reason == SessionSwitchReason.SessionLock)
            Post(SystemChange.Lock);
        else if (e.Reason == SessionSwitchReason.SessionUnlock)
            Post(SystemChange.Unlock);
    }

    private void Power(object sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend)
            Post(SystemChange.Suspend);
        else if (e.Mode == PowerModes.Resume)
            Post(SystemChange.Resume);
    }

    private void Time(object? sender, EventArgs e) => Post(SystemChange.Clock);
    private void Preference(object sender, UserPreferenceChangedEventArgs e) => Post(SystemChange.TimeZone);

    private void Post(SystemChange change) => dispatcher.InvokeAsync(() =>
    {
        if (disposed)
            return;
        if (change is SystemChange.Clock or SystemChange.TimeZone or SystemChange.Resume)
        {
            TimeZoneInfo.ClearCachedData();
            var local = TimeZoneInfo.Local.Id;
            if (change == SystemChange.TimeZone && zone == local)
                return;
            zone = local;
        }
        session.SystemChanged(change);
    }, DispatcherPriority.Send);

    public void Dispose()
    {
        disposed = true;
        SystemEvents.SessionSwitch -= Switch;
        SystemEvents.PowerModeChanged -= Power;
        SystemEvents.TimeChanged -= Time;
        SystemEvents.UserPreferenceChanged -= Preference;
    }
}
