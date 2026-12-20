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

    internal static Task WithSession(Action<MainWindow, DesktopSession, Clock, SettingsStore> check, bool background = false, int timeoutSeconds = 10) =>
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
        }, timeoutSeconds);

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
        var dialog = Child(main, "RequestAccess");
        Control<ListBox>(dialog, "TargetType").SelectedIndex = 1;
        Control<TextBox>(dialog, "TargetId").Text = "pad";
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
            var dialog = Child(main, "RequestAccess");
            var target = Control<TextBox>(dialog, "TargetId");
            Assert.Equal("example.org", target.Text);
            Control<TextBox>(dialog, "Reason").Text = "test";
            target.Text = "https://example.org";
            Assert.False(Control<Button>(dialog, "Hold").IsEnabled);
            Assert.Null(session.PendingHold);
            target.Text = "example.org";
            Assert.True(Control<Button>(dialog, "Hold").IsEnabled);
            Space(Control<Button>(dialog, "Hold"), Keyboard.PreviewKeyDownEvent);
            Assert.Equal(new AccessTarget(TargetKind.Website, "example.org"), session.PendingHold);
        }
        finally { main.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task MissingPathRequestsReselection() => WithSession((main, _, _, _) =>
    {
        Control<ListBox>(main, "Profiles").SelectedIndex = 0;
        var editor = Child(main, "EditProfile");
        Control<TextBox>(editor, "Applications").Text = @"exe:Z:\ytiv-absent\pad.exe";
        Assert.Contains("重选", Control<TextBlock>(editor, "AppWarning").Text);
    });
    [InteractiveFact]
    public Task ManualReleaseSelectsTargetInside() => WithSession((main, session, clock, _) =>
    {
        var dialog = Child(main, "RequestAccess");
        Assert.Equal(0, Control<ListBox>(dialog, "TargetType").SelectedIndex);
        var reason = Control<TextBox>(dialog, "Reason");
        reason.Text = "test";
        var hold = Control<Button>(dialog, "Hold");
        Assert.False(hold.IsEnabled);
        Control<ListBox>(dialog, "TargetType").SelectedIndex = 1;
        var target = Control<TextBox>(dialog, "TargetId");
        target.Text = "allowed";
        Assert.False(hold.IsEnabled);
        target.Text = "pad";
        Assert.True(hold.IsEnabled);
        Space(hold, Keyboard.PreviewKeyDownEvent);
        Assert.False(target.IsEnabled);
        session.SystemChanged(SystemChange.Suspend);
        Assert.True(target.IsEnabled);
        Assert.False(session.HasGrant(Pad));
    });

    [InteractiveFact]
    public Task HoldLocksDraftAndShowsProgress() => WithSession((main, session, clock, _) =>
    {
        main.OpenRelease(Pad);
        var dialog = main.OwnedWindows[0];
        var reason = Control<TextBox>(dialog, "Reason");
        reason.Text = "test";
        var hold = Control<Button>(dialog, "Hold");
        Space(hold, Keyboard.PreviewKeyDownEvent);
        Assert.False(reason.IsEnabled);
        clock.UtcNow = clock.UtcNow.AddSeconds(29);
        session.Tick();
        Assert.Equal(29, Control<ProgressBar>(dialog, "Bar").Value);
        Space(hold, Keyboard.PreviewKeyUpEvent);
        Assert.True(reason.IsEnabled);
        Assert.Equal(0, Control<ProgressBar>(dialog, "Bar").Value);
        Assert.False(session.HasGrant(Pad));
    });

    [InteractiveFact]
    public Task EndShowsEventAndReplacesRequest() => WithSession((main, session, clock, _) =>
    {
        var dialog = Child(main, "EndSession");
        Assert.False(Control<Button>(dialog, "BeginEnd").IsEnabled);
        Assert.Contains("#study", Control<TextBlock>(dialog, "EventTitle").Text);
        Control<TextBox>(dialog, "Reason").Text = "test";
        Click(dialog, "BeginEnd");
        Assert.False(Control<TextBox>(dialog, "Reason").IsVisible);
        Assert.True(Control<ProgressBar>(dialog, "Bar").IsVisible);
        main.OpenRelease(Pad);
        Assert.False(session.EndRequested);
        Assert.False(dialog.IsVisible);
        var open = Assert.Single(main.OwnedWindows.Cast<Window>());
        main.OpenRelease(new(TargetKind.Website, "allowed.org"));
        Assert.Same(open, Assert.Single(main.OwnedWindows.Cast<Window>()));
    });
}
