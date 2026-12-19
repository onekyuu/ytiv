using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Ytiv.Core;
using Ytiv.Desktop;
using static Ytiv.Interactive.Tests.DesktopTests;

namespace Ytiv.Interactive.Tests;

public class ReleaseTests
{
    private static readonly AccessTarget Pad = new(TargetKind.Application, "pad");

    internal static Task WithSession(Action<MainWindow, DesktopSession, Clock, SettingsStore> check, bool background = false) =>
        EditorTests.OnDesktop(() =>
        {
            var folder = Directory.CreateTempSubdirectory("ytiv-hold-");
            var store = new SettingsStore(folder.FullName);
            var profile = new FocusProfile("study", "学习")
            {
                Tags = ["#study"], AppIds = ["pad"], ApplicationMode = ListMode.Block
            };
            store.Save(new([profile], LinkEnabled: true));
            var clock = new Clock();
            var session = new DesktopSession(store, clock);
            session.Publish([new("lesson", clock.UtcNow, clock.UtcNow.AddHours(1), Title: "#study")]);
            var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
            try
            {
                if (!background)
                    window.Show();
                check(window, session, clock, store);
            }
            finally
            {
                window.Close();
                folder.Delete(recursive: true);
            }
        });

    internal static void Space(Button button, RoutedEvent type) =>
        button.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(button)!,
            Environment.TickCount, Key.Space) { RoutedEvent = type });

    [InteractiveFact]
    public Task KeyboardReleaseResetsProgressAndContinuousHoldGrants() => WithSession((main, session, clock, _) =>
    {
        main.OpenRelease(Pad);
        var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
        var reason = Control<TextBox>(dialog, "Reason");
        var hold = Control<Button>(dialog, "Hold");
        reason.Text = "test";
        Space(hold, Keyboard.PreviewKeyDownEvent);
        clock.UtcNow = clock.UtcNow.AddSeconds(29);
        Space(hold, Keyboard.PreviewKeyUpEvent);
        clock.UtcNow = clock.UtcNow.AddSeconds(1);
        session.Tick();
        Assert.False(session.HasGrant(Pad));
        Space(hold, Keyboard.PreviewKeyDownEvent);
        clock.UtcNow = clock.UtcNow.AddSeconds(30);
        session.Tick();
        Assert.True(session.HasGrant(Pad));
        Assert.Equal("", reason.Text);
    });

    [InteractiveFact]
    public Task PointerCaptureLossCancelsRequest() => WithSession((main, session, clock, _) =>
    {
        main.OpenRelease(Pad);
        var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
        Control<TextBox>(dialog, "Reason").Text = "test";
        var hold = Control<Button>(dialog, "Hold");
        hold.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Left)
            { RoutedEvent = UIElement.PreviewMouseLeftButtonDownEvent });
        Assert.Equal(Pad, session.PendingHold);
        clock.UtcNow = clock.UtcNow.AddSeconds(29);
        hold.ReleaseMouseCapture();
        session.Tick();
        Assert.Null(session.PendingHold);
        clock.UtcNow = clock.UtcNow.AddSeconds(1);
        session.Tick();
        Assert.False(session.HasGrant(Pad));
    });

    [InteractiveFact]
    public Task StatusOpensSpecificBlockedTarget() => WithSession((main, session, clock, _) =>
    {
        var target = Control<TextBox>(main, "TargetId");
        target.Text = "pad";
        Click(main, "RequestAccess");
        var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
        Assert.Contains("pad", Control<TextBlock>(dialog, "Heading").Text);
        Control<TextBox>(dialog, "Reason").Text = "test";
        Space(Control<Button>(dialog, "Hold"), Keyboard.PreviewKeyDownEvent);
        session.SystemChanged(SystemChange.Lock);
        Assert.Null(session.PendingHold);
        clock.UtcNow = clock.UtcNow.AddMinutes(1);
        session.SystemChanged(SystemChange.Unlock);
        Assert.False(session.HasGrant(Pad));
    });

    [InteractiveFact]
    public Task EndButtonWaitsForSixtySecondsAndExplicitClick() => WithSession((main, session, clock, store) =>
    {
        Click(main, "EndSession");
        var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
        var reason = Control<TextBox>(dialog, "Reason");
        const string marker = "synthetic-private-marker";
        reason.Text = marker;
        Click(dialog, "BeginEnd");
        Assert.Equal("", reason.Text);
        var confirm = Control<Button>(dialog, "ConfirmEnd");
        clock.UtcNow = clock.UtcNow.AddSeconds(59);
        session.Tick();
        Assert.False(confirm.IsEnabled);
        clock.UtcNow = clock.UtcNow.AddSeconds(1);
        session.Tick();
        Assert.True(confirm.IsEnabled);
        Assert.NotNull(session.Decision.Current);
        Click(dialog, "ConfirmEnd");
        Assert.Null(session.Decision.Current);
        session.Save(session.Settings);
        foreach (var path in Directory.GetFiles(Path.GetDirectoryName(store.FilePath)!))
            Assert.DoesNotContain(marker, File.ReadAllText(path));
    });

    [InteractiveFact]
    public Task CancelOrSessionSwitchInvalidatesConfirmation() => WithSession((main, session, clock, _) =>
    {
        Window StartRequest()
        {
            Click(main, "EndSession");
            var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
            Control<TextBox>(dialog, "Reason").Text = "test";
            Click(dialog, "BeginEnd");
            return dialog;
        }
        Click(StartRequest(), "CancelRequest");
        clock.UtcNow = clock.UtcNow.AddSeconds(60);
        session.ConfirmEnd();
        Assert.Equal("lesson", session.Decision.Current?.Event.Id);
        var previous = StartRequest();
        session.Publish([new("replacement", clock.UtcNow, clock.UtcNow.AddHours(1), Title: "#study")]);
        Assert.False(previous.IsVisible);
        clock.UtcNow = clock.UtcNow.AddSeconds(60);
        session.ConfirmEnd();
        Assert.Equal("replacement", session.Decision.Current?.Event.Id);
    });

    [InteractiveFact]
    public Task BackgroundLaunchCanOpenReleaseBeforeFirstShow() => WithSession((main, session, clock, _) =>
    {
        Assert.False(main.IsVisible);
        Assert.Null(Record.Exception(() => main.OpenRelease(Pad)));
        Assert.True(Assert.Single(main.OwnedWindows.Cast<Window>()).IsVisible);
    }, background: true);

    [InteractiveFact]
    public Task LegacyTagPreservesWebsiteRelease() => EditorTests.OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-legacy-");
        var store = new SettingsStore(folder.FullName);
        var profile = new FocusProfile("study", "学习")
        {
            Tags = ["#study", "#old,test"], Domains = ["example.org"], WebsiteMode = ListMode.Block
        };
        File.WriteAllBytes(store.FilePath, System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(
            new DesktopSettings([profile], LinkEnabled: true)));
        var clock = new Clock();
        var session = new DesktopSession(store, clock);
        session.Publish([new("lesson", clock.UtcNow, clock.UtcNow.AddHours(1), Title: "#study")]);
        var main = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            main.Show();
            Control<ComboBox>(main, "TargetType").SelectedIndex = 1;
            var target = Control<TextBox>(main, "TargetId");
            target.Text = "https://example.org";
            Click(main, "RequestAccess");
            Assert.Empty(main.OwnedWindows.Cast<Window>());
            target.Text = "example.org";
            Click(main, "RequestAccess");
            var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
            Assert.Contains("example.org", Control<TextBlock>(dialog, "Heading").Text);
        }
        finally { main.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task MissingPathRequestsReselection() => WithSession((main, _, _, _) =>
    {
        Control<TextBox>(main, "Applications").Text = @"exe:Z:\ytiv-absent\pad.exe";
        Assert.Contains("重选", Control<TextBlock>(main, "AppWarning").Text);
    });
}
