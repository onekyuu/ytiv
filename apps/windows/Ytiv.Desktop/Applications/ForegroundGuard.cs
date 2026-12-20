using Ytiv.Core;
using System.IO;

namespace Ytiv.Desktop.Applications;

public sealed record WindowInfo(nint Handle, int ProcessId, long Started, string Path, string? Package = null,
    string ClassName = "")
{
    public bool Essential
    {
        get
        {
            if (ProcessId == Environment.ProcessId || ClassName is "IME" or "MSCTFIME UI" or
                "Shell_TrayWnd" or "Shell_SecondaryTrayWnd" or "Progman" or "WorkerW") return true;
            var system = Environment.GetFolderPath(Environment.SpecialFolder.Windows) + "\\";
            if (!Path.StartsWith(system, StringComparison.OrdinalIgnoreCase)) return false;
            return System.IO.Path.GetFileName(Path).ToLowerInvariant() is
                "explorer.exe" or "sihost.exe" or "shellexperiencehost.exe" or "shellhost.exe" or
                "startmenuexperiencehost.exe" or "searchhost.exe" or "ctfmon.exe" or "textinputhost.exe" or
                "chsime.exe" or "chtime.exe" or "jpnime.exe" or "osk.exe" or "taskmgr.exe" or "lockapp.exe" or
                "logonui.exe" or "winlogon.exe" or "consent.exe" or "credentialuibroker.exe" or
                "securityhealthsystray.exe" or "credentialsdialoghost.exe" or "microsoft.aad.brokerplugin.exe";
        }
    }

    public string? Id => AppCatalog.Identify(Path, Package);
}

public interface IWindows
{
    event Action? Switched;
    nint Foreground { get; }
    WindowInfo? Inspect(nint handle);
    bool Minimize(nint handle);
    bool Minimized(nint handle);
    bool Restore(nint handle);
}

public sealed class ForegroundGuard : IDisposable
{
    private readonly DesktopSession session;
    private readonly IWindows windows;

    private readonly Browser.BrowserSession? browser;

    public ForegroundGuard(DesktopSession session, IWindows windows, Browser.BrowserSession? browser = null)
    {
        this.session = session;
        this.windows = windows;
        this.browser = browser;
        windows.Switched += Check;
        session.Changed += Check;
        Check();
    }

    private WindowInfo? blocked;
    private string? blockedEvent;
    private string? blockedProfile;
    public AccessTarget? Blocked => blocked?.Id is { } id && blockedEvent == session.Decision.Current?.Event.Id && blockedProfile == session.Decision.Current?.Profile.Id
        ? new(TargetKind.Application, id) : null;
    public string Warning { get; private set; } = "";
    private void Warn()
    {
        if (Warning.Length > 0) return;
        Warning = "覆盖不足，无法识别或切离此窗口。";
        Notice?.Invoke();
    }
    public event Action? Notice;

    public bool ReturnToWindow()
    {
        if (blocked == null || Blocked is not { } target || !session.HasGrant(target) ||
            windows.Inspect(blocked.Handle) != blocked || !windows.Minimized(blocked.Handle)) return false;
        return windows.Restore(blocked.Handle);
    }

    private void Check()
    {
        var focus = session.Decision.Current;
        if (focus?.Event.Id != blockedEvent || focus?.Profile.Id != blockedProfile) blocked = null;
        if (focus == null) Warning = "";
        if (pending is { } request)
        {
            pending = null;
            Confirm(request.Window, request.Event, request.Profile);
        }
        var previous = attempted;
        attempted = null;
        if (focus == null || focus.Profile.ApplicationMode == ListMode.Unrestricted && browser?.Fallback != true) return;
        var handle = windows.Foreground;
        if (handle == 0) return;
        var window = windows.Inspect(handle);
        if (window?.Essential == true) return;
        if (window?.Id is not { } id)
        {
            Warn();
            return;
        }
        if (focus.Profile.Permits(id) && browser?.Restricts(id) != true ||
            session.HasGrant(new(TargetKind.Application, id))) return;
        if (previous == (window, focus.Event.Id, focus.Profile.Id))
        {
            attempted = previous;
            return;
        }
        if (windows.Inspect(handle) != window || windows.Foreground != handle ||
            session.Decision.Current != focus || session.HasGrant(new(TargetKind.Application, id))) return;
        attempted = (window, focus.Event.Id, focus.Profile.Id);
        if (windows.Minimize(handle))
        {
            if (windows.Minimized(handle)) Confirm(window, focus.Event.Id, focus.Profile.Id);
            else pending = attempted;
        }
        else Warn();
    }

    private (WindowInfo Window, string Event, string Profile)? pending;

    private void Confirm(WindowInfo window, string eventId, string profileId)
    {
        if (session.Decision.Current is not { } current || current.Event.Id != eventId ||
            current.Profile.Id != profileId || windows.Inspect(window.Handle) != window) return;
        if (!windows.Minimized(window.Handle))
        {
            if (windows.Foreground == window.Handle) Warn();
            return;
        }
        Warning = "";
        blocked = window;
        blockedEvent = eventId;
        blockedProfile = profileId;
        Notice?.Invoke();
    }

    private (WindowInfo Window, string Event, string Profile)? attempted;

    public void Dispose()
    {
        windows.Switched -= Check;
        session.Changed -= Check;
    }
}
