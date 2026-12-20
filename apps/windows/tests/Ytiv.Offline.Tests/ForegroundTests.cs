using System.Text.Json;
using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Applications;

namespace Ytiv.Offline.Tests;

public class ForegroundTests
{
    private static readonly WindowInfo Pad = new(42, 101, 99, @"C:\Apps\pad.exe");

    private sealed class Windows : IWindows
    {
        public event Action? Switched;
        public nint Foreground { get; set; } = Pad.Handle;
        public WindowInfo? Current = Pad;
        public Queue<WindowInfo?> Reads { get; } = new();
        public WindowInfo? Inspect(nint handle) => Reads.Count == 0 ? Current : Reads.Dequeue();
        public int Calls;
        public bool Success = true;
        public bool Minimize(nint handle) { Calls++; return Success; }
        public bool IsMinimized = true;
        public bool Minimized(nint handle) => IsMinimized;
        public bool Restore(nint handle) => true;
        public void Notify() => Switched?.Invoke();
    }

    private static DesktopSession Study(OfflineEnvironment env)
    {
        var session = new DesktopSession(new(env.Config.FullName), env.Clock);
        session.Save(new([new FocusProfile("study", "学习") { Calendars = ["学习"], ApplicationMode = ListMode.Allow },
            new FocusProfile("interview", "面试") { Tags = ["#jp"] }], LinkEnabled: true));
        return session;
    }

    private static FocusEvent[] Overlap()
    {
        var cases = JsonSerializer.Deserialize<JsonElement>(File.ReadAllBytes(
            Path.Combine(AppContext.BaseDirectory, "fixtures", "focus-timelines.json")));
        var example = cases.EnumerateArray().Single(c => c.GetProperty("id").GetString() == "overlap");
        return example.GetProperty("events").EnumerateArray().Select(e => new FocusEvent(
            e.GetProperty("id").GetString()!, DateTimeOffset.FromUnixTimeSeconds(e.GetProperty("start").GetInt32()),
            DateTimeOffset.FromUnixTimeSeconds(e.GetProperty("end").GetInt32()),
            e.TryGetProperty("calendar", out var c) ? c.GetString()! : "",
            Notes: e.TryGetProperty("notes", out var n) ? n.GetString()! : "")).ToArray();
    }

    [Fact]
    public void LateMinimizeCannotFollowChangedProfile()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows { IsMinimized = false };
        using var guard = new ForegroundGuard(session, windows);
        var item = new FocusEvent("same", env.Clock.UtcNow, env.Clock.UtcNow.AddHours(1), "学习");
        session.Publish([item]);
        Assert.Equal(1, windows.Calls);
        windows.IsMinimized = true;
        session.Publish([item with { Title = "#jp" }]);
        Assert.Equal("interview", session.Decision.Current?.Profile.Id);
        Assert.Null(guard.Blocked);
    }

    [Fact]
    public void StartSwitchExpiryAndExit()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows();
        var guard = new ForegroundGuard(session, windows);
        session.Publish(Overlap());
        Assert.Equal(1, windows.Calls);
        windows.Current = Pad with { ProcessId = 102 };
        windows.Notify();
        Assert.Equal(2, windows.Calls);
        Assert.True(session.BeginHold(new(TargetKind.Application, Pad.Id!), "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        windows.Notify();
        Assert.Equal(2, windows.Calls);
        env.Clock.Advance(TimeSpan.FromMinutes(3));
        session.Tick();
        Assert.Equal(3, windows.Calls);
        env.Clock.Advance(TimeSpan.FromMinutes(27));
        session.Tick();
        Assert.Equal("interview", session.Decision.Current?.Profile.Id);
        windows.Notify();
        Assert.Equal(3, windows.Calls);
        env.Clock.Advance(TimeSpan.FromMinutes(30));
        session.Tick();
        Assert.Equal(4, windows.Calls);
        guard.Dispose();
        windows.Notify();
        session.Tick();
        Assert.Equal(4, windows.Calls);
    }

    [Fact]
    public void RejectStaleDestroyedAndReusedWindows()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows { Foreground = 0 };
        using var guard = new ForegroundGuard(session, windows);
        session.Publish(Overlap());
        Assert.Equal(0, windows.Calls);
        windows.Foreground = Pad.Handle;
        windows.Reads.Enqueue(Pad);
        windows.Reads.Enqueue(null);
        windows.Notify();
        Assert.Equal(0, windows.Calls);
        windows.Reads.Enqueue(Pad);
        windows.Reads.Enqueue(Pad with { Started = 200 });
        windows.Notify();
        Assert.Equal(0, windows.Calls);
        windows.Notify();
        session.Tick();
        windows.Notify();
        Assert.Equal(1, windows.Calls);
        windows.Foreground = 0;
        windows.Notify();
        windows.Foreground = Pad.Handle;
        windows.Notify();
        Assert.Equal(2, windows.Calls);
    }

    [Fact]
    public void EssentialWindowsStayAvailable()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows { Current = Pad with { ProcessId = Environment.ProcessId } };
        using var guard = new ForegroundGuard(session, windows);
        session.Publish(Overlap());
        Assert.Equal(0, windows.Calls);
        foreach (var file in new[] { "explorer.exe", "TextInputHost.exe", "ctfmon.exe", "CredentialUIBroker.exe",
            "LogonUI.exe", "LockApp.exe", "consent.exe" })
        {
            windows.Current = Pad with { Path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), file) };
            windows.Notify();
            Assert.Equal(0, windows.Calls);
        }
        windows.Current = Pad with { ClassName = "IME" };
        windows.Notify();
        Assert.Equal(0, windows.Calls);
        windows.Current = Pad with { Path = @"C:\Tools\explorer.exe" };
        windows.Notify();
        Assert.Equal(1, windows.Calls);
    }

    [Fact]
    public void BlockedNoticeAllowsOnlyOriginalWindowAfterGrant()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows();
        using var guard = new ForegroundGuard(session, windows);
        session.Publish(Overlap());
        var target = new AccessTarget(TargetKind.Application, Pad.Id!);
        Assert.Equal(target, guard.Blocked);
        Assert.False(guard.ReturnToWindow());
        Assert.True(session.BeginHold(target, "test"));
        env.Clock.Advance(TimeSpan.FromSeconds(30));
        session.Tick();
        windows.Current = Pad with { ProcessId = 103 };
        Assert.False(guard.ReturnToWindow());
        windows.Current = Pad;
        Assert.True(guard.ReturnToWindow());
    }

    [Fact]
    public void CoverageFailureDoesNotRetryEveryTick()
    {
        using var env = new OfflineEnvironment();
        var session = Study(env);
        var windows = new Windows { Current = null };
        using var guard = new ForegroundGuard(session, windows);
        session.Publish(Overlap());
        Assert.Contains("覆盖不足", guard.Warning);
        windows.Current = Pad;
        windows.Success = false;
        windows.Notify();
        session.Tick();
        session.Tick();
        Assert.Equal(1, windows.Calls);
        Assert.Null(guard.Blocked);
        Assert.Contains("覆盖不足", guard.Warning);
        session.Publish([]);
        Assert.Empty(guard.Warning);
    }
}
