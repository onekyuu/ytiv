using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Threading;
using System.IO;
using System.Windows.Input;
using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Applications;
using static Ytiv.Interactive.Tests.DesktopTests;
using Ytiv.TestPad;

namespace Ytiv.Interactive.Tests;

public class WindowTests
{
    [InteractiveFact]
    public Task NativeMinimizeAndRestoreKeepDraft() => EditorTests.OnDesktop(() =>
    {
        var pad = new EditorWindow { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            pad.Show();
            var text = Assert.IsType<TextBox>(pad.Content);
            text.Text = "未保存";
            var handle = new WindowInteropHelper(pad).Handle;
            using var windows = new DesktopWindows(pad.Dispatcher);
            var info = Assert.IsType<WindowInfo>(windows.Inspect(handle));
            Assert.Equal(AppCatalog.Browse(Environment.ProcessPath!)?.Id, info.Id);
            Assert.True(windows.Minimize(handle));
            Pump();
            Assert.True(windows.Minimized(handle));
            windows.Restore(handle);
            Pump();
            Assert.False(windows.Minimized(handle));
            Assert.Equal("未保存", text.Text);
        }
        finally { pad.Close(); }
    });

    [InteractiveFact(duration: true)]
    public Task TrayTimerGrantsThenWaitsForManualEnd() => EditorTests.OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-duration-");
        var session = new DesktopSession(new SettingsStore(folder.FullName));
        var profile = new FocusProfile("test", "合成测试")
        {
            Calendars = ["测试"], ApplicationMode = ListMode.Block, AppIds = [@"exe:C:\SYNTHETIC\PAD.EXE"]
        };
        session.Save(new([profile], LinkEnabled: true, GuideDismissed: true));
        var start = session.Clock.UtcNow;
        session.Publish([new("test", start, start.AddMinutes(10), "测试", "合成日程")]);
        var main = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            using var tray = new Tray(main, session, () => { });
            tray.Open();
            var pad = new PadWindows();
            using var guard = new ForegroundGuard(session, pad);
            main.AttachGuard(guard);
            pad.ForegroundPad();
            var release = Child(main, "AllowApp");
            Control<TextBox>(release, "Reason").Text = "test";
            var began = session.Clock.Elapsed;
            ReleaseTests.Space(Control<Button>(release, "Hold"), Keyboard.PreviewKeyDownEvent);
            while (release.IsVisible && session.Clock.Elapsed - began < TimeSpan.FromSeconds(35)) Pump();
            Assert.False(release.IsVisible);
            Assert.True(session.Clock.Elapsed - began >= TimeSpan.FromSeconds(30));
            Assert.True(session.HasGrant(guard.Blocked!));
            Click(main, "ReturnApp");
            Assert.Equal((nint)1, pad.Foreground);
            var end = Child(main, "EndSession");
            Control<TextBox>(end, "Reason").Text = "test";
            began = session.Clock.Elapsed;
            Click(end, "BeginEnd");
            var confirm = Control<Button>(end, "ConfirmEnd");
            Assert.False(confirm.IsEnabled);
            while (!confirm.IsEnabled && session.Clock.Elapsed - began < TimeSpan.FromSeconds(65)) Pump();
            Assert.True(session.Clock.Elapsed - began >= TimeSpan.FromSeconds(60));
            Assert.NotNull(session.Decision.Current);
            Click(end, "ConfirmEnd");
            Assert.Null(session.Decision.Current);
        }
        finally
        {
            main.Close();
            folder.Delete(true);
        }
    }, timeoutSeconds: 115);

    internal static void Pump()
    {
        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        timer.Tick += (_, _) => { timer.Stop(); frame.Continue = false; };
        timer.Start();
        Dispatcher.PushFrame(frame);
    }
}
