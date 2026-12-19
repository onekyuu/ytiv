using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Threading;
using Ytiv.Desktop.Applications;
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

    private static void Pump()
    {
        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        timer.Tick += (_, _) => { timer.Stop(); frame.Continue = false; };
        timer.Start();
        Dispatcher.PushFrame(frame);
    }
}
