using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Threading;
using Microsoft.Win32.SafeHandles;

namespace Ytiv.Desktop.Applications;

public sealed class DesktopWindows : IWindows, IDisposable
{
    private const uint ForegroundEvent = 3;
    private const uint SkipOwnProcess = 2;
    private const uint QueryLimitedInformation = 0x1000;
    private readonly WinEvent callback;
    private readonly nint hook;
    private readonly int sessionId;
    public event Action? Switched;
    public nint Foreground => GetForegroundWindow();

    public DesktopWindows(Dispatcher dispatcher)
    {
        using var current = Process.GetCurrentProcess();
        sessionId = current.SessionId;
        callback = (_, _, _, _, _, _, _) => dispatcher.BeginInvoke(() => Switched?.Invoke());
        hook = SetWinEventHook(ForegroundEvent, ForegroundEvent, 0, callback, 0, 0, SkipOwnProcess);
    }

    public WindowInfo? Inspect(nint handle)
    {
        if (handle == 0 || GetWindowThreadProcessId(handle, out var pid) == 0 ||
            !ProcessIdToSessionId(pid, out var session) || session != sessionId) return null;
        using var process = OpenProcess(QueryLimitedInformation, false, pid);
        var path = new StringBuilder(32768);
        int size = path.Capacity;
        if (process.IsInvalid || !QueryFullProcessImageName(process, 0, path, ref size) ||
            !GetProcessTimes(process, out var started, out _, out _, out _)) return null;
        var package = new StringBuilder(256);
        size = package.Capacity;
        string? appId = GetApplicationUserModelId(process, ref size, package) == 0 ? package.ToString() : null;
        var name = new StringBuilder(256);
        if (GetClassName(handle, name, name.Capacity) == 0) return null;
        return new(handle, pid, started, path.ToString(), appId, name.ToString());
    }

    public bool Minimize(nint handle) => ShowWindowAsync(handle, 6);
    public bool Minimized(nint handle) => IsIconic(handle);
    public bool Restore(nint handle) => ShowWindowAsync(handle, 9) && SetForegroundWindow(handle);
    [DllImport("user32")] private static extern bool IsIconic(nint handle);
    [DllImport("user32")] private static extern bool SetForegroundWindow(nint handle);
    public void Dispose()
    {
        if (hook != 0) UnhookWinEvent(hook);
    }

    private delegate void WinEvent(nint hook, uint kind, nint hwnd, int obj, int child, uint thread, uint time);
    [DllImport("user32")] private static extern nint SetWinEventHook(uint min, uint max, nint module,
        WinEvent callback, int process, int thread, uint flags);
    [DllImport("user32")] private static extern bool UnhookWinEvent(nint hook);
    [DllImport("user32")] private static extern nint GetForegroundWindow();
    [DllImport("user32")] private static extern int GetWindowThreadProcessId(nint handle, out int pid);
    [DllImport("user32", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(nint handle, StringBuilder name, int length);
    [DllImport("user32")] private static extern bool ShowWindowAsync(nint handle, int command);
    [DllImport("kernel32")] private static extern bool ProcessIdToSessionId(int pid, out int session);
    [DllImport("kernel32")] private static extern SafeProcessHandle OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32", CharSet = CharSet.Unicode)]
    private static extern bool QueryFullProcessImageName(SafeProcessHandle process, int flags, StringBuilder path, ref int size);
    [DllImport("kernel32", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int GetApplicationUserModelId(SafeProcessHandle process, ref int size, StringBuilder appId);
    [DllImport("kernel32")] private static extern bool GetProcessTimes(SafeProcessHandle process, out long created,
        out long exit, out long kernel, out long user);
}
