using System.Runtime.InteropServices;
using System.Windows;
using Forms = System.Windows.Forms;
using Ytiv.Desktop;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using static Ytiv.Interactive.Tests.DesktopTests;
using static Ytiv.Interactive.Tests.ReleaseTests;

namespace Ytiv.Interactive.Tests;

public class AccessibilityTests
{
    [StructLayout(LayoutKind.Sequential)]
    private struct RectPixels { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")]
    private static extern nint SendMessageW(nint window, int message, nint wparam, ref RectPixels bounds);

    internal static void Dpi(Window window, int dpi, int width = 800, int height = 600)
    {
        var bounds = new RectPixels { Left = 10, Top = 10, Right = 10 + width * dpi / 96, Bottom = 10 + height * dpi / 96 };
        // WM_DPICHANGED 仅投递给测试创建的窗口，不改变系统显示设置。
        SendMessageW(new WindowInteropHelper(window).Handle, 0x02E0, dpi | (dpi << 16), ref bounds);
        window.Dispatcher.Invoke(() => { }, DispatcherPriority.ContextIdle);
        window.UpdateLayout();
        Assert.Equal(dpi, VisualTreeHelper.GetDpi(window).PixelsPerInchX);
    }

    private static void Press(Button button)
    {
        Assert.True(button.IsEnabled && button.IsVisible && button.Focusable && button.IsTabStop);
        FocusManager.SetFocusedElement(Window.GetWindow(button), button);
        var source = PresentationSource.FromVisual(button)!;
        foreach (var type in new[] { Keyboard.KeyDownEvent, Keyboard.KeyUpEvent })
            button.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, source, Environment.TickCount, Key.Space)
                { RoutedEvent = type });
    }

    [InteractiveFact]
    public Task KeyboardEditingAtBothScales() => WithSession((window, session, clock, store) =>
    {
        foreach (int dpi in new[] { 96, 144 })
        {
            Dpi(window, dpi);
            window.UpdateLayout();
            Press(Control<Button>(window, "CreateProfile"));
            window.UpdateLayout();
            var editor = Assert.Single(window.OwnedWindows.Cast<Window>());
            Dpi(editor, dpi, 560, 590);
            var name = Control<TextBox>(editor, "ProfileName");
            name.Text = $"模式 {dpi}";
            Press(Control<Button>(editor, "SaveProfile"));
            Assert.Equal($"模式 {dpi}", store.Load().Profiles.Last().Name);
        }
    });

    [InteractiveFact]
    public Task KeyboardReleaseAtBothScales() => WithSession((main, session, clock, _) =>
    {
        foreach (int dpi in new[] { 96, 144 })
        {
            Dpi(main, dpi);
            var target = new Ytiv.Core.AccessTarget(Ytiv.Core.TargetKind.Application, "pad");
            Press(Control<Button>(main, "RequestAccess"));
            var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
            Dpi(dialog, dpi, 420, 340);
            Control<ListBox>(dialog, "TargetType").SelectedIndex = 1;
            Control<TextBox>(dialog, "TargetId").Text = target.Value;
            Control<TextBox>(dialog, "Reason").Text = "test";
            var button = Control<Button>(dialog, "Hold");
            Assert.True(button.Focusable && button.IsVisible && button.IsTabStop);
            Space(button, Keyboard.PreviewKeyDownEvent);
            clock.UtcNow = clock.UtcNow.AddSeconds(30);
            session.Tick();
            Assert.True(session.HasGrant(target));
            clock.UtcNow = clock.UtcNow.AddMinutes(3);
            session.Tick();
            Assert.False(session.HasGrant(target));
            Press(Control<Button>(main, "EndSession"));
            dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
            Dpi(dialog, dpi, 420, 340);
            Control<TextBox>(dialog, "Reason").Text = "test";
            Press(Control<Button>(dialog, "BeginEnd"));
            clock.UtcNow = clock.UtcNow.AddMinutes(1);
            session.Tick();
            Assert.True(Control<Button>(dialog, "ConfirmEnd").IsEnabled);
            Press(Control<Button>(dialog, "CancelRequest"));
            Assert.Empty(main.OwnedWindows.Cast<Window>());
        }
    });

    private static void ChooseMenuItem(Forms.ContextMenuStrip menu, int index)
    {
        menu.Show(30, 30);
        menu.Items[index].Select();
        var enter = Forms.Message.Create(menu.Handle, 0x0100, (int)Forms.Keys.Enter, 0);
        menu.PreProcessMessage(ref enter);
    }

    [InteractiveFact]
    public Task KeyboardTrayOpenAndExit() => WithSession((main, session, _, _) =>
    {
        bool exit = false;
        using var tray = new Tray(main, session, () => exit = true);
        foreach (var dpi in new[] { 96, 144 })
        {
            Dpi(main, dpi);
            main.Close();
            Assert.False(main.IsVisible);
            ChooseMenuItem(tray.Menu, 1);
            Assert.True(main.IsVisible);
            Assert.False(exit);
            ChooseMenuItem(tray.Menu, 2);
            Assert.True(exit);
            exit = false;
        }
    });

    [DllImport("user32.dll")]
    private static extern bool GetKeyboardState([Out] byte[] state);

    [DllImport("user32.dll")]
    private static extern bool SetKeyboardState(byte[] state);

    // 只改变当前测试 STA 的按键状态，不向桌面发送输入。
    private static void Shortcut(Window window, Key modifier, Key key)
    {
        var state = new byte[256];
        Assert.True(GetKeyboardState(state));
        try
        {
            var pressed = new byte[256];
            pressed[KeyInterop.VirtualKeyFromKey(modifier)] = 0x80;
            pressed[modifier == Key.LeftCtrl ? 0x11 : 0x12] = 0x80;
            Assert.True(SetKeyboardState(pressed));
            var args = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!,
                Environment.TickCount, key) { RoutedEvent = Keyboard.PreviewKeyDownEvent };
            window.RaiseEvent(args);
            Assert.True(args.Handled, $"快捷键 {modifier} + {key}，实际修饰键 {Keyboard.Modifiers}");
        }
        finally { Assert.True(SetKeyboardState(state)); }
    }

    [InteractiveFact]
    public Task SidebarShortcutsAtMinimumSize() => WithSession((main, session, _, store) =>
    {
        foreach (var dpi in new[] { 96, 144 })
        {
            Dpi(main, dpi, 620, 440);
            var count = store.Load().Profiles.Length;
            Shortcut(main, Key.LeftCtrl, Key.N);
            var editor = Assert.Single(main.OwnedWindows.Cast<Window>());
            Click(editor, "CancelEdit");
            Assert.Equal(count, store.Load().Profiles.Length);
            Shortcut(main, Key.LeftCtrl, Key.OemComma);
            var settings = Assert.Single(main.OwnedWindows.Cast<Window>());
            settings.UpdateLayout();
            Assert.True(Control<Button>(settings, "ChooseSource").IsVisible);
            settings.Close();
            var list = Control<ListBox>(main, "Profiles");
            list.SelectedIndex = 0;
            Shortcut(main, Key.LeftAlt, Key.C);
            Assert.Equal(count + 1, store.Load().Profiles.Length);
            Shortcut(main, Key.LeftAlt, Key.U);
            Assert.Equal(count - 1, list.SelectedIndex);
        }
    });
}
