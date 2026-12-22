using System.IO;
using System.Net.Http;
using Ytiv.Desktop.Cloud;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using Ytiv.Core;
using Ytiv.Desktop;
using static Ytiv.Interactive.Tests.EditorTests;

namespace Ytiv.Interactive.Tests;

public class DesktopTests
{
    internal static T Control<T>(Window window, string name) where T : FrameworkElement =>
        Assert.IsAssignableFrom<T>(window.FindName(name));

    internal static void Click(Window window, string name)
    {
        var button = Control<ButtonBase>(window, name);
        Assert.True(button.IsEnabled);
        button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
    }

    private static Task InWindow(Action<MainWindow, SettingsStore> check, Action<SettingsStore>? seed = null,
        Func<Ytiv.Desktop.Applications.AppChoice[]>? installed = null) =>
        OnDesktop(() =>
        {
            var folder = Directory.CreateTempSubdirectory("ytiv-ui-");
            var store = new SettingsStore(folder.FullName);
            seed?.Invoke(store);
            var window = new MainWindow(new DesktopSession(store))
            {
                ShowActivated = false, ShowInTaskbar = false,
                InstalledApplications = installed ?? Ytiv.Desktop.Applications.AppCatalog.Installed
            };
            try
            {
                window.Show();
                check(window, store);
            }
            finally
            {
                window.Close();
                folder.Delete(recursive: true);
            }
        });

    [InteractiveFact]
    public Task CorruptFileShowsRecoveryBeforeEditing() => InWindow((window, store) =>
    {
        Assert.True(Control<FrameworkElement>(window, "RecoveryPanel").IsVisible);
        Assert.False(Control<FrameworkElement>(window, "Workspace").IsEnabled);
        Click(window, "ResetSettings");
        Assert.True(Control<FrameworkElement>(window, "Workspace").IsEnabled);
        Assert.Empty(store.Load().Profiles);
    }, store => File.WriteAllText(store.FilePath, "{"));

    private static ListBox Modes(MainWindow window)
    {
        window.UpdateLayout();
        return Control<ListBox>(window, "Profiles");
    }

    private static FocusProfile Selected(ListBox list) => Assert.IsType<FocusProfile>(list.SelectedItem);

    [InteractiveFact]
    public Task ManualWithoutCalendar() => InWindow((window, store) =>
    {
        var dialog = Child(window, "ManualFocus");
        Control<TextBox>(dialog, "Minutes").Text = "0";
        Click(dialog, "ConfirmManual");
        Assert.False(string.IsNullOrEmpty(Control<TextBlock>(dialog, "Issue").Text));
        Control<TextBox>(dialog, "Minutes").Text = "25";
        Click(dialog, "ConfirmManual");
        Assert.True(Control<FrameworkElement>(window, "AccessPanel").IsVisible);
        Assert.False(Control<ButtonBase>(window, "ManualFocus").IsEnabled);
        Assert.False(store.Load().LinkEnabled);
    }, store => store.Save(new([new FocusProfile("work", "写作")], GuideDismissed: true)));

    [InteractiveFact]
    public Task CreateProfilePersistsSelection() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        Assert.Equal(Selected(list).Id, Assert.Single(new SettingsStore(
            Path.GetDirectoryName(store.FilePath)!).Load().Profiles).Id);
    });

    [InteractiveFact]
    public Task DuplicateIsDisabledWithANewIdentity() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        var original = Selected(list);
        Click(window, "CopyProfile");
        var copy = Selected(list);
        Assert.NotEqual(original.Id, copy.Id);
        Assert.False(copy.IsEnabled);
        Assert.Equal(2, store.Load().Profiles.Length);
    });

    [InteractiveFact]
    public Task EditCopyDoesNotRewriteOriginal() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        Click(window, "CopyProfile");
        var editor = Child(window, "EditProfile");
        Control<TextBox>(editor, "ProfileName").Text = "面试";
        Control<TextBox>(editor, "Tags").Text = "#jp";
        Assert.Null(editor.FindName("Calendars"));
        var picker = Child(editor, "PickCalendars");
        Control<Panel>(picker, "Choices").Children.OfType<CheckBox>()
            .Single(b => (string)b.Content == "日语学习").IsChecked = true;
        Click(picker, "Done");
        Control<TextBox>(editor, "Applications").Text = "pad";
        Control<TextBox>(editor, "Domains").Text = "Example.org";
        Control<ListBox>(editor, "SitePolicy").SelectedIndex = 1;
        Click(editor, "SaveProfile");
        var saved = store.Load().Profiles;
        Assert.Empty(saved[0].Tags);
        Assert.Equal("面试", Selected(list).Name);
        Assert.Equal("#jp", Assert.Single(saved[1].Tags));
        Assert.Equal("日语学习", Assert.Single(saved[1].Calendars));
        Assert.Equal("pad", Assert.Single(saved[1].AppIds));
        Assert.Equal("example.org", Assert.Single(saved[1].Domains));
        Assert.Equal(ListMode.Allow, saved[1].WebsiteMode);
    }, store => store.Save(new([], Calendars: Calendars(), GuideDismissed: true)));

    [InteractiveFact]
    public Task TogglePersistsAfterReload() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        Click(window, "ToggleProfile");
        Assert.False(Selected(list).IsEnabled);
        Assert.False(store.Load().Profiles[0].IsEnabled);
        Click(window, "ToggleProfile");
        Assert.True(store.Load().Profiles[0].IsEnabled);
    });

    private static IEnumerable<T> Descendants<T>(DependencyObject parent) where T : DependencyObject
    {
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(parent); ++i)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is T match)
                yield return match;
            foreach (var item in Descendants<T>(child))
                yield return item;
        }
    }

    [InteractiveFact]
    public Task DragChangesPriorityAcrossRestart() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        CreateSaved(window);
        var second = Selected(list);
        window.UpdateLayout();
        var source = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(1);
        var handle = Assert.Single(Descendants<Thumb>(source));
        handle.RaiseEvent(new DragCompletedEventArgs(0, -source.ActualHeight, false));
        Assert.Equal(second.Id, store.Load().Profiles[0].Id);
        Assert.Equal(0, list.SelectedIndex);
        Menu(list, 0, "下移");
        Assert.Equal(second.Id, store.Load().Profiles[1].Id);
    });

    [InteractiveFact]
    public Task DeleteOnlySelectedProfileAfterConfirmation() => InWindow((window, store) =>
    {
        var list = Modes(window);
        CreateSaved(window);
        var original = Selected(list);
        Click(window, "CopyProfile");
        Click(window, "DeleteProfile");
        Assert.Equal(2, store.Load().Profiles.Length);
        Click(window, "ConfirmDelete");
        Assert.Equal(original.Id, Assert.Single(store.Load().Profiles).Id);
        Assert.Equal(original.Id, Selected(list).Id);
    });

    [InteractiveFact]
    public Task GeneralPreferencesSurviveRestart() => InWindow((window, store) =>
    {
        var dialog = Child(window, "Settings");
        Control<ComboBox>(dialog, "Duration").SelectedIndex = 2;
        Switch(dialog, "LinkEnabled");
        Assert.True(store.Load().LinkEnabled);
        Assert.Equal(3, store.Load().TemporaryAccessMinutes);
        Click(dialog, "SavePreferences");
        var settings = new DesktopSession(store).Settings;
        Assert.Equal(5, settings.TemporaryAccessMinutes);
        Assert.True(settings.LinkEnabled);
    }, store => store.Save(new([], Calendars: Calendars(), GuideDismissed: true)));

    internal sealed class Clock : IClock
    {
        public DateTimeOffset UtcNow { get; set; } = DateTimeOffset.UnixEpoch;
        public TimeSpan Elapsed => UtcNow - DateTimeOffset.UnixEpoch;
    }

    [InteractiveFact]
    public Task CloseToTrayStillUpdatesAndReopensSummary() => OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-tray-");
        var store = new SettingsStore(folder.FullName);
        var profile = new FocusProfile("study", "学习")
        {
            Calendars = ["学习"], ApplicationMode = ListMode.Block, AppIds = ["pad"]
        };
        store.Save(new([profile], LinkEnabled: true, GuideDismissed: true));
        var clock = new Clock();
        var session = new DesktopSession(store, clock);
        var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        var tray = new Tray(window, session, () => { });
        try
        {
            window.Show();
            Modes(window).SelectedIndex = 0;
            session.Publish([new("lesson", clock.UtcNow.AddSeconds(1), clock.UtcNow.AddSeconds(121), "学习", "合成练习")]);
            window.Close();
            Assert.False(window.IsVisible);
            clock.UtcNow = clock.UtcNow.AddSeconds(1);
            session.Tick();
            Assert.Contains("学习", tray.Status);
            Assert.Contains("02:00", tray.Status);
            tray.Open();
            Assert.True(window.IsVisible);
            Assert.Null(Modes(window).SelectedItem);
            Assert.Contains("合成练习", Control<TextBlock>(window, "EventSummary").Text);
            Assert.Contains("pad", Control<TextBlock>(window, "RulesSummary").Text);
        }
        finally
        {
            tray.Dispose();
            window.Close();
            folder.Delete(recursive: true);
        }
    });

    internal sealed class RunEntry : IRunEntry
    {
        private string? command;
        public bool DisabledBySystem { get; set; }
        public string? Read() => command;
        public void Write(string? value) => command = value;
    }

    [InteractiveFact]
    public Task LoginControlDefaultsOffWithoutRegistryAccess() => InWindow((window, store) =>
    {
        var login = Control<ToggleButton>(Child(window, "Settings"), "Login");
        Assert.False(login.IsChecked);
        Assert.False(login.IsEnabled);
        window.OwnedWindows[0].Close();
        var entry = new RunEntry { DisabledBySystem = true };
        var startup = new LoginStartup(entry, @"C:\Synthetic\Ytiv.exe");
        var connected = new MainWindow(new DesktopSession(store), startup) { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            connected.Show();
            var settings = Child(connected, "Settings");
            Switch(settings, "Login");
            Assert.False(Control<ToggleButton>(settings, "Login").IsChecked);
            Assert.Contains("失败", Control<TextBlock>(settings, "Issue").Text);
            entry.DisabledBySystem = false;
            Switch(settings, "Login");
            Assert.True(startup.Enabled);
            settings.Close();
            settings = Child(connected, "Settings");
            Assert.True(Control<ToggleButton>(settings, "Login").IsChecked);
        }
        finally { connected.Close(); }
    });

    [InteractiveFact]
    public Task CalendarControlsOfferCalDavAndNameSuggestions() => InWindow((window, store) =>
    {
        var picker = Child(Child(window, "CreateProfile"), "PickCalendars");
        Assert.Empty(Control<Panel>(picker, "Choices").Children);
        picker.Close();
        window.OwnedWindows[0].Close();
        var source = Child(Child(window, "Settings"), "ChooseSource");
        var provider = Control<ComboBox>(source, "Provider");
        Assert.Null(source.FindName("NotionToken"));
        Assert.Equal(2, provider.Items.Count);
        provider.SelectedValue = Source.CalDAV;
        var interval = Control<TextBlock>(source, "DavInterval");
        Assert.True(interval.IsVisible);
        Assert.Contains("每 1 分钟", interval.Text);
        Assert.True(Control<TextBox>(source, "DavServer").IsVisible);
        Assert.True(Control<TextBox>(source, "DavUsername").IsVisible);
        var secret = Control<PasswordBox>(source, "DavPassword");
        Assert.True(secret.IsVisible);
        secret.Password = "synthetic";
        provider.SelectedValue = Source.Google;
        Assert.False(interval.IsVisible);
        Assert.Empty(secret.Password);
        Assert.False(secret.IsVisible);
        Assert.Equal(SelectionMode.Multiple, Control<ListBox>(source, "ResourcesList").SelectionMode);
        Assert.False(Control<Button>(source, "ApplySource").IsEnabled);
        Click(source, "CancelSource");
        Assert.Null(store.Load().Calendars);
    });

    private sealed class DirectoryResponse : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            Task.FromResult(new HttpResponseMessage { Content = new StringContent(
                """{"items":[{"id":"one","summary":"学习"},{"id":"two","summary":"工作"}]}""") });
    }

    [InteractiveFact]
    public Task GoogleSelectionOnlyCommitsAfterConfirmation() => OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-mapping-");
        var store = new SettingsStore(folder.FullName);
        var session = new DesktopSession(store);
        var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        using var http = new HttpClient(new DirectoryResponse());
        try
        {
            var manager = new CloudManager(session, new(folder.FullName), new(http),
                (_, bytes, _, _) => Task.FromResult(new Access("test", bytes)));
            var logins = 0;
            window.Attach(manager, (_, _) => { ++logins; return Task.FromResult(new Access("test", [1])); });
            window.Show();
            var settings = Child(window, "Settings");
            var source = Child(settings, "ChooseSource");
            Click(source, "LoadCatalog");
            Control<ListBox>(source, "ResourcesList").SelectAll();
            Assert.Null(manager.Current);
            Click(source, "ApplySource");
            Assert.Equal(2, manager.Current!.Resources.Length);

            source = Child(settings, "ChooseSource");
            Click(source, "LoadCatalog");
            Assert.Equal(2, Control<ListBox>(source, "ResourcesList").SelectedItems.Count);
            Click(source, "ApplySource");
            Assert.Equal(1, logins);
            Assert.Equal(Source.Google, manager.Current.Source);
        }
        finally { window.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task CalendarApplyCancelAndDisconnect() => OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-calendar-");
        var store = new SettingsStore(folder.FullName);
        var session = new DesktopSession(store);
        var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        using var http = new HttpClient(new DirectoryResponse());
        try
        {
            var manager = new CloudManager(session, new(folder.FullName), new(http));
            window.Attach(manager, (_, _) => Task.FromResult(new Access("test", [1])));
            window.Show();
            var settings = Child(window, "Settings");
            var source = Child(settings, "ChooseSource");
            Click(source, "LoadCatalog");
            var list = Control<ListBox>(source, "ResourcesList");
            Assert.Equal(2, list.Items.Count);
            list.SelectedIndex = 1;
            Click(source, "ApplySource");
            Assert.Equal("工作", Assert.Single(store.Load().Calendars!.Active!.Resources).Name);
            Assert.Contains("工作", Control<TextBlock>(settings, "CloudStatus").Text);
            settings.Close();
            var editor = Child(window, "CreateProfile");
            var picker = Child(editor, "PickCalendars");
            Assert.Equal("工作", Assert.Single(Control<Panel>(picker, "Choices").Children.OfType<CheckBox>()).Content);
            picker.Close();
            editor.Close();
            settings = Child(window, "Settings");
            source = Child(settings, "ChooseSource");
            Click(source, "LoadCatalog");
            Control<ListBox>(source, "ResourcesList").SelectAll();
            Click(source, "CancelSource");
            Assert.Single(manager.Current!.Resources);
            Assert.Equal(Source.Google, manager.Current?.Source);
            source = Child(settings, "ChooseSource");
            Click(source, "DisconnectSource");
            Click(source, "KeepSource");
            Assert.Equal(Source.Google, manager.Current?.Source);
            Click(source, "DisconnectSource");
            Click(source, "ConfirmDisconnect");
            Assert.Null(manager.Current);
        }
        finally { window.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task RetryCleanupWithoutActiveSource() => OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-cleanup-");
        var session = new DesktopSession(new SettingsStore(folder.FullName));
        var manager = new CloudManager(session, new(folder.FullName));
        var id = Guid.NewGuid();
        manager.Commit(new(Source.Google, id, [new("g", "学习")]), [1]);
        var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            window.Attach(manager, (_, _) => throw new InvalidOperationException());
            window.Show();
            var settings = Child(window, "Settings");
            var path = Path.Combine(folder.FullName, "credentials", id + ".bin");
            using (File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                var source = Child(settings, "ChooseSource");
                Click(source, "DisconnectSource");
                Click(source, "ConfirmDisconnect");
                Assert.Contains("待清理", Control<TextBlock>(settings, "CloudStatus").Text);
            }
            Click(settings, "RetryCleanup");
            Assert.False(File.Exists(path));
            Assert.DoesNotContain("待清理", Control<TextBlock>(settings, "CloudStatus").Text);
        }
        finally { window.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task SkipAndReopenGuideWithoutChrome() => InWindow((window, store) =>
    {
        window.OpenStatus();
        var guide = Assert.Single(window.OwnedWindows.Cast<Window>());
        Assert.True(guide.IsVisible);
        Click(guide, "SkipGuide");
        Assert.False(guide.IsVisible);
        Assert.True(Control<Button>(window, "CreateProfile").IsEnabled);
        Assert.True(store.Load().GuideDismissed);
        Assert.False(store.Load().LinkEnabled);
        Assert.Null(store.Load().Calendars);
        var settings = Child(window, "Settings");
        guide = Child(settings, "ShowGuide");
        Assert.True(guide.IsVisible);
        Click(guide, "GuideChrome");
        Assert.True(Control<Button>(Assert.Single(settings.OwnedWindows.Cast<Window>()), "CopyPath").IsVisible);
    });

    private static void TwoProfiles(SettingsStore store) => store.Save(new([
        new("a", "面试练习") { ApplicationMode = ListMode.Allow, AppIds = ["pad"], Domains = ["example.org"] },
        new("b", "阅读学习") { IsEnabled = false }
    ], GuideDismissed: true));

    [InteractiveFact]
    public Task SidebarOpensReadOnlyDetails() => InWindow((window, store) =>
    {
        var list = Control<ListBox>(window, "Profiles");
        Assert.True(list.IsVisible);
        Assert.Null(list.SelectedItem);
        list.SelectedIndex = 0;
        window.UpdateLayout();
        Assert.True(Control<TextBlock>(window, "ProfileTitle").IsVisible);
        Assert.Equal("面试练习", Control<TextBlock>(window, "ProfileTitle").Text);
        Assert.DoesNotContain(Descendants<TextBox>(window), t => t.IsVisible);
        Click(window, "CurrentStatus");
        Assert.Null(list.SelectedItem);
        Assert.False(store.Load().Profiles[1].IsEnabled);
    }, TwoProfiles);

    [InteractiveFact]
    public Task DetailListsRulesAndEmptyTrigger() => InWindow((window, store) =>
    {
        Modes(window).SelectedIndex = 0;
        window.UpdateLayout();
        var text = Descendants<TextBlock>(window).Where(t => t.IsVisible).Select(t => t.Text);
        Assert.Contains("未设置触发条件", text);
        Assert.Contains(text, t => t.Contains("白名单"));
        Assert.Contains(text, t => t.Contains("example.org"));
        Assert.Contains(text, t => t.Contains("pad"));
    }, TwoProfiles);

    private static void Menu(ListBox list, int index, string header)
    {
        list.UpdateLayout();
        list.Dispatcher.Invoke(() => { }, System.Windows.Threading.DispatcherPriority.ContextIdle);
        var row = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(index);
        Assert.NotNull(row.ContextMenu);
        row.ContextMenu.PlacementTarget = row;
        row.ContextMenu.IsOpen = true;
        var item = row.ContextMenu.Items.OfType<MenuItem>().Single(m => m.Header.ToString() == header);
        item.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        row.ContextMenu.IsOpen = false;
    }

    [InteractiveFact]
    public Task MenuCopiesItsOwnTarget() => InWindow((window, store) =>
    {
        var list = Modes(window);
        list.SelectedIndex = 0;
        Menu(list, 1, "复制");
        Assert.Equal("阅读学习 副本", Selected(list).Name);
        Assert.False(Selected(list).IsEnabled);
        Assert.NotEqual("b", Selected(list).Id);
        Assert.Equal(Selected(list).Id, store.Load().Profiles.Last().Id);
    }, TwoProfiles);

    [InteractiveFact]
    public Task NamedDeletionCanBeCancelled() => InWindow((window, store) =>
    {
        var list = Modes(window);
        list.SelectedIndex = 1;
        Click(window, "DeleteProfile");
        window.UpdateLayout();
        Assert.Contains(Descendants<TextBlock>(window), t => t.IsVisible && t.Text.Contains("阅读学习") && t.Text.Contains("独立名单"));
        Click(window, "CancelDelete");
        Assert.Equal(2, store.Load().Profiles.Length);
        Menu(list, 0, "删除…");
        Click(window, "ConfirmDelete");
        Assert.Equal("b", Selected(list).Id);
        Click(window, "DeleteProfile");
        Click(window, "ConfirmDelete");
        Assert.Empty(store.Load().Profiles);
        Assert.True(Control<Button>(window, "CurrentStatus").IsEnabled);
        Assert.Null(list.SelectedItem);
    }, TwoProfiles);

    [InteractiveFact]
    public Task RestoreBackupBeforeEditing() => InWindow((window, store) =>
    {
        Click(window, "RestoreBackup");
        Assert.Equal(2, store.Load().Profiles.Length);
        Assert.True(Control<FrameworkElement>(window, "Workspace").IsEnabled);
    }, store =>
    {
        TwoProfiles(store);
        store.Save(new([]));
        File.WriteAllText(store.FilePath, "{");
    });

    [InteractiveFact]
    public Task ReorderKeepsSelection() => InWindow((window, store) =>
    {
        var list = Modes(window);
        list.SelectedIndex = 0;
        window.UpdateLayout();
        var row = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(1);
        Assert.Single(Descendants<Thumb>(row)).RaiseEvent(new DragCompletedEventArgs(0, -row.ActualHeight, false));
        Assert.Equal("b", store.Load().Profiles[0].Id);
        Assert.Equal("a", Selected(list).Id);
        MainWindow.MoveEarlier.Execute(null, list);
        Assert.Equal("a", new DesktopSession(store).Settings.Profiles[0].Id);
        Assert.Equal("a", Selected(list).Id);
    }, TwoProfiles);

    [InteractiveFact]
    public Task MinimumWindowKeepsActions() => InWindow((window, store) =>
    {
        window.Width = 620;
        window.Height = 440;
        window.UpdateLayout();
        var list = Control<ListBox>(window, "Profiles");
        Assert.True(list.IsVisible && list.Focusable && list.ActualHeight > 40);
        list.SelectedIndex = 49;
        list.ScrollIntoView(list.SelectedItem);
        window.UpdateLayout();
        var row = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(49);
        var grip = Assert.Single(Descendants<Thumb>(row));
        Assert.True(grip.TranslatePoint(new Point(grip.ActualWidth, 0), list).X <= list.ActualWidth - 12,
            "长列表滚动条不可覆盖排序手柄");
        var edit = Control<Button>(window, "EditProfile");
        var detail = Control<ScrollViewer>(window, "Detail");
        Assert.True(edit.TranslatePoint(new Point(edit.ActualWidth, 0), detail).X <= detail.ActualWidth - 12,
            "详情滚动条不可覆盖编辑按钮");
        foreach (var name in new[] { "CreateProfile", "Settings" })
        {
            var action = Control<Button>(window, name);
            Assert.True(action.IsVisible && action.Focusable);
            Assert.InRange(action.TranslatePoint(new Point(0, action.ActualHeight), window).Y, 1, window.ActualHeight);
        }
    }, store => store.Save(new([.. Enumerable.Range(0, 50).Select(i => new FocusProfile(i.ToString(), "长名称" + i))],
        GuideDismissed: true)));

    internal static Window Child(Window parent, string button)
    {
        Click(parent, button);
        return Assert.Single(parent.OwnedWindows.Cast<Window>());
    }

    private static void CreateSaved(MainWindow window)
    {
        var editor = Child(window, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "学习";
        Click(editor, "SaveProfile");
    }

    [InteractiveFact]
    public Task CancelCreationIsClean() => InWindow((main, store) =>
    {
        Click(main, "CreateProfile");
        Assert.False(File.Exists(store.FilePath));
        var editor = Assert.Single(main.OwnedWindows.Cast<Window>());
        Assert.Empty(Control<TextBox>(editor, "ProfileName").Text);
        Assert.False(Control<Button>(editor, "SaveProfile").IsEnabled);
        Click(editor, "CancelEdit");
        Assert.False(File.Exists(store.FilePath));
        Child(main, "IdleCreate").Close();
        Assert.False(File.Exists(store.FilePath));
    });

    [InteractiveFact]
    public Task EditFailureKeepsDraftAndSnapshot() => ReleaseTests.WithSession((main, session, _, store) =>
    {
        Modes(main).SelectedIndex = 0;
        var editor = Child(main, "EditProfile");
        Assert.True(Control<TextBlock>(editor, "SnapshotHint").IsVisible);
        Control<ToggleButton>(editor, "Enabled").IsChecked = false;
        Click(editor, "CancelEdit");
        Assert.True(store.Load().Profiles[0].IsEnabled);
        Menu(Modes(main), 0, "编辑");
        editor = Assert.Single(main.OwnedWindows.Cast<Window>());
        var domains = Control<TextBox>(editor, "Domains");
        domains.Text = "https://example.org";
        Assert.False(Control<Button>(editor, "SaveProfile").IsEnabled);
        domains.Text = "example.org";
        using (File.Open(store.FilePath, FileMode.Open, FileAccess.Read, FileShare.Read))
            Click(editor, "SaveProfile");
        Assert.True(editor.IsVisible);
        Assert.Equal("example.org", domains.Text);
        Assert.Empty(store.Load().Profiles[0].Domains);
        Click(editor, "SaveProfile");
        Assert.Equal("example.org", Assert.Single(store.Load().Profiles[0].Domains));
        Assert.Empty(session.Decision.Current!.Profile.Domains);
    });

    internal static CalendarSettings Calendars() => new(Source.Google, [new(Source.Google, Guid.NewGuid(),
        [new("1", "日语学习"), new("2", "工作，面试"), new("3", "日语学习")])]);

    [InteractiveFact]
    public Task PickCalendarsByWholeName() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "日语";
        Assert.Contains(Descendants<Button>(editor), b => b.Content?.ToString() == "选择日历…");
        var picker = Child(editor, "PickCalendars");
        var options = Control<Panel>(picker, "Choices").Children.OfType<CheckBox>().ToArray();
        Assert.Equal(2, options.Length);
        foreach (var box in options) box.IsChecked = true;
        Click(picker, "Done");
        var remove = Control<Panel>(editor, "ChosenCalendars").Children.OfType<DockPanel>()
            .SelectMany(p => p.Children.OfType<Button>()).Single(b => b.Tag as string == "日语学习");
        remove.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Click(editor, "SaveProfile");
        Assert.Equal("工作，面试", Assert.Single(store.Load().Profiles[0].Calendars));
        Assert.False(store.Load().LinkEnabled);
        editor = Child(main, "EditProfile");
        picker = Child(editor, "PickCalendars");
        var work = Control<Panel>(picker, "Choices").Children.OfType<CheckBox>().Single(b => (string)b.Content == "工作，面试");
        Assert.True(work.IsChecked);
        work.IsChecked = false;
        Click(picker, "Done");
        Click(editor, "SaveProfile");
        Assert.Empty(store.Load().Profiles[0].Calendars);
    }, store => store.Save(new([], Calendars: Calendars(), GuideDismissed: true)));

    [InteractiveFact]
    public Task PagesOnlyEditableInWebsiteAllowList() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "写作";
        var policy = Control<ListBox>(editor, "SitePolicy");
        var pages = Control<TextBox>(editor, "AllowedPages");
        Assert.False(pages.IsVisible);
        policy.SelectedIndex = 1;
        Assert.True(pages.IsVisible);
        const string url = "https://www.bilibili.com/video/BV1AbC2De3Fg";
        pages.Text = url + "/?trackid=demo\n" + url + "?p=2";
        Assert.False(Control<Button>(editor, "SaveProfile").IsEnabled);
        policy.SelectedIndex = 2;
        Assert.False(pages.IsVisible);
        Assert.True(Control<Button>(editor, "SaveProfile").IsEnabled);
        policy.SelectedIndex = 1;
        pages.Text = url + "/?p=2\nhttps://example.net/A?x=a,b";
        Click(editor, "SaveProfile");
        var profile = Assert.Single(store.Load().Profiles);
        Assert.Equal<string>([url, "https://example.net/A?x=a,b"], profile.AllowedPages);
        Assert.Empty(profile.Domains);
    });

    [InteractiveFact]
    public Task BatchInputRejectsDuplicates() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "测试";
        Control<TextBox>(editor, "Tags").Text = "#jp、#work，#test,#abc #study\n#read";
        var domains = Control<TextBox>(editor, "Domains");
        domains.Text = "A.org、b.org，c.org\nd.org e.org";
        Assert.True(Control<Button>(editor, "SaveProfile").IsEnabled);
        domains.Text += ",a.org";
        Assert.False(Control<Button>(editor, "SaveProfile").IsEnabled);
        domains.Text = "A.org、b.org，c.org\nd.org e.org";
        Click(editor, "SaveProfile");
        var p = Assert.Single(store.Load().Profiles);
        Assert.Empty(p.Calendars);
        Assert.Equal<string>(["#jp", "#work", "#test", "#abc", "#study", "#read"], p.Tags);
        Assert.Equal<string>(["a.org", "b.org", "c.org", "d.org", "e.org"], p.Domains);
    });

    [InteractiveFact]
    public Task PolicySegmentsPreserveLists() => InWindow((main, store) =>
    {
        Modes(main).SelectedIndex = 0;
        var editor = Child(main, "EditProfile");
        Assert.Contains(Descendants<TextBlock>(editor), t => t.Text.Contains("未提交"));
        var app = Control<ListBox>(editor, "AppPolicy");
        var site = Control<ListBox>(editor, "SitePolicy");
        Assert.Equal(1, app.SelectedIndex);
        Assert.Equal(0, site.SelectedIndex);
        app.SelectedIndex = 0;
        site.SelectedIndex = 2;
        Click(editor, "SaveProfile");
        var p = store.Load().Profiles[0];
        Assert.Equal(ListMode.Unrestricted, p.ApplicationMode);
        Assert.Equal(ListMode.Block, p.WebsiteMode);
        Assert.Equal("pad", Assert.Single(p.AppIds));
        Assert.Equal("example.org", Assert.Single(p.Domains));
    }, TwoProfiles);
    [InteractiveFact]
    public Task ApplicationIdentitiesStayDistinct() => InWindow((main, store) =>
    {
        Modes(main).SelectedIndex = 0;
        var editor = Child(main, "EditProfile");
        Assert.Contains(Descendants<Button>(editor), b => b.Content?.ToString() == "添加应用…");
        Control<TextBox>(editor, "Applications").Text = "exe:C:\\A\\pad.exe\nexe:D:\\B\\pad.exe\napp:pad!App";
        Assert.Contains("重选", Control<TextBlock>(editor, "AppWarning").Text);
        Click(editor, "SaveProfile");
        Assert.Equal<string>(["pad", @"exe:C:\A\pad.exe", @"exe:D:\B\pad.exe", "app:pad!App"], store.Load().Profiles[0].AppIds);
    }, TwoProfiles);

    private static void Switch(Window window, string name)
    {
        var toggle = Control<ToggleButton>(window, name);
        Assert.True(toggle.IsEnabled);
        toggle.IsChecked = !toggle.IsChecked;
        Click(window, name);
    }

    [InteractiveFact]
    public Task BackgroundNotificationFailureSurvivesUntilSettings() => OnDesktop(() =>
    {
        var folder = Directory.CreateTempSubdirectory("ytiv-remind-");
        var clock = new Clock();
        var session = new DesktopSession(new SettingsStore(folder.FullName), clock);
        session.Save(new([new("one", "学习") { Calendars = ["测试"] }], LinkEnabled: true, GuideDismissed: true));
        var alerts = new Queue<string>(["检查系统通知设置", "测试通知未送达"]);
        var main = new MainWindow(session)
        {
            ShowActivated = false, ShowInTaskbar = false, SendNotification = _ => alerts.Dequeue()
        };
        try
        {
            using var tray = new Tray(main, session, () => { });
            session.Publish([new("first", clock.UtcNow, clock.UtcNow.AddMinutes(1), "测试")]);
            clock.UtcNow = clock.UtcNow.AddMinutes(1);
            session.Tick();
            Assert.False(main.IsVisible);
            tray.Open();
            var settings = Child(main, "Settings");
            var issue = Control<TextBlock>(settings, "ReminderIssue");
            Assert.Equal("检查系统通知设置", issue.Text);
            settings.UpdateLayout();
            Descendants<Button>(settings).Single(b => b.Content?.ToString() == "发送测试通知")
                .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Assert.Equal("测试通知未送达", issue.Text);
            Assert.Empty(alerts);
        }
        finally { main.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task SettingsOrderAndNoSource() => InWindow((main, store) =>
    {
        var settings = Child(main, "Settings");
        var sections = Descendants<TextBlock>(settings).Select(t => t.Text)
            .Where(t => new[] { "日历与自动专注", "Chrome", "临时放行时长", "专注提醒", "启动" }.Contains(t));
        Assert.Equal(new[] { "日历与自动专注", "Chrome", "临时放行时长", "专注提醒", "启动" }, sections);
        Assert.False(Control<ToggleButton>(settings, "LinkEnabled").IsEnabled);
        Assert.Contains("选择", Control<TextBlock>(settings, "CloudStatus").Text);
    });

    [InteractiveFact]
    public Task ImmediateRemindersIgnoreDurationDraft() => InWindow((main, store) =>
    {
        var settings = Child(main, "Settings");
        Control<ComboBox>(settings, "Duration").SelectedIndex = 4;
        Control<TextBox>(settings, "Minutes").Text = "0";
        Assert.False(Control<Button>(settings, "SavePreferences").IsEnabled);
        Switch(settings, "SwitchNotifications");
        Assert.False(store.Load().SwitchNotifications);
        Switch(settings, "EndNotifications");
        Assert.False(Control<ToggleButton>(settings, "SwitchNotifications").IsEnabled);
        Switch(settings, "NotificationSound");
        Assert.False(store.Load().NotificationSound);
        Assert.False(store.Load().EndNotifications);
        Assert.Contains("正整数", Control<TextBlock>(settings, "Issue").Text);
        Control<TextBox>(settings, "Minutes").Text = "42";
        settings.Close();
        Assert.Equal(3, store.Load().TemporaryAccessMinutes);
        settings = Child(main, "Settings");
        Control<ComboBox>(settings, "Duration").SelectedIndex = 4;
        Control<TextBox>(settings, "Minutes").Text = "12";
        using (File.Open(store.FilePath, FileMode.Open, FileAccess.Read, FileShare.Read))
            Click(settings, "SavePreferences");
        Assert.True(settings.IsVisible);
        Click(settings, "SavePreferences");
        Assert.Equal(12, store.Load().TemporaryAccessMinutes);
        Assert.False(store.Load().EndNotifications);
    });

    [InteractiveFact]
    public Task ConnectionDialogsReturnToSettings() => InWindow((main, store) =>
    {
        var settings = Child(main, "Settings");
        var chrome = Child(settings, "ChromeSetup");
        Assert.Contains(Descendants<TextBlock>(chrome), t => t.Text.Contains("chrome://extensions"));
        Control<ComboBox>(chrome, "Browser").SelectedIndex = 1;
        Assert.Contains(Descendants<TextBlock>(chrome), t => t.Text.Contains("edge://extensions"));
        Assert.Contains(Descendants<TextBlock>(chrome), t => t.Text.Contains("InPrivate"));
        chrome.Close();
        Assert.True(settings.IsEnabled);
        var source = Child(settings, "ChooseSource");
        Click(source, "CancelSource");
        Assert.True(settings.IsEnabled);
        Assert.Null(store.Load().Calendars);
    });

    [InteractiveFact]
    public Task WelcomeOffersSetupWithoutAccess() => InWindow((main, store) =>
    {
        main.OpenStatus();
        var guide = Assert.Single(main.OwnedWindows.Cast<Window>());
        Click(guide, "GuideCalendar");
        var settings = Assert.Single(main.OwnedWindows.Cast<Window>());
        Assert.True(Control<Button>(settings, "ChooseSource").IsVisible);
        Assert.Null(store.Load().Calendars);
        Assert.False(store.Load().LinkEnabled);
    });

    [InteractiveFact]
    public Task BrowserSettingsFollowLiveSync() => ReleaseTests.WithSession((main, session, clock, store) =>
    {
        var browser = new Ytiv.Desktop.Browser.BrowserSession(session, () => null);
        main.AttachBrowser(browser);
        browser.Reply("""{"type":"ping"}"""u8.ToArray());
        var settings = Child(main, "Settings");
        var text = Control<TextBlock>(settings, "BrowserStatus");
        Assert.Contains("已收到连接探测", text.Text);
        Assert.Contains("尚未收到规则同步", text.Text);
        browser.Reply("""{"type":"sync","v":1,"incognito":true}"""u8.ToArray());
        session.Tick();
        Assert.Contains("已连接", text.Text);
        Assert.Contains("无痕已授权", text.Text);
        clock.UtcNow = clock.UtcNow.AddSeconds(11);
        session.Tick();
        Assert.Contains("已断开", text.Text);
        browser.Reply("""{"type":"sync","v":1,"incognito":false}"""u8.ToArray());
        session.Tick();
        Assert.Contains("无痕未授权", text.Text);
    });

    internal sealed class Registration : Ytiv.Desktop.Distribution.IHostRegistration
    {
        private readonly Dictionary<bool, string?> views = [];
        public string? Read(bool x64) => views.GetValueOrDefault(x64);
        public void Write(bool x64, string? value) => views[x64] = value;
    }

    [InteractiveFact]
    public Task ChromeRemovalRequiresConfirmation() => InWindow((main, store) =>
    {
        var directory = Path.GetDirectoryName(store.FilePath)!;
        Directory.CreateDirectory(Path.Combine(directory, "Chrome"));
        File.WriteAllText(Path.Combine(directory, "Chrome", "manifest.json"), "{}");
        File.WriteAllText(Path.Combine(directory, "Ytiv.Host.exe"), "");
        var registration = new Registration();
        main.AttachIntegration(new(directory, directory, registration));
        var settings = Child(main, "Settings");
        var guide = Child(settings, "ChromeSetup");
        Click(guide, "Repair");
        Assert.NotNull(registration.Read(true));
        Click(guide, "RemoveIntegration");
        Click(guide, "CancelRemoval");
        Assert.NotNull(registration.Read(false));
        Click(guide, "RemoveIntegration");
        Click(guide, "ConfirmRemoval");
        Assert.Null(registration.Read(true));
        Assert.Null(registration.Read(false));
        Assert.Contains("手动移除", Control<TextBlock>(guide, "IntegrationMessage").Text);
    });

    [InteractiveFact]
    public Task FailedToggleAndReorderKeepSelection() => InWindow((main, store) =>
    {
        var list = Modes(main);
        list.SelectedIndex = 1;
        using var locked = File.Open(store.FilePath, FileMode.Open, FileAccess.Read, FileShare.Read);
        Switch(main, "ToggleProfile");
        Assert.False(Control<ToggleButton>(main, "ToggleProfile").IsChecked);
        MainWindow.MoveEarlier.Execute(null, list);
        Assert.Equal(1, list.SelectedIndex);
        Assert.Equal("b", Selected(list).Id);
        Assert.False(store.Load().Profiles[1].IsEnabled);
    }, TwoProfiles);
    [InteractiveFact]
    public Task IdleExplainsCalendarSetup() => InWindow((main, store) =>
    {
        Assert.Contains(Descendants<TextBlock>(main), t => t.IsVisible && t.Text.Contains("开启日历"));
        Assert.False(Control<Button>(main, "RequestAccess").IsVisible);
        Assert.True(Child(main, "IdleSettings").IsVisible);
    });

    [InteractiveFact]
    public Task CountdownAndGrantsUseSessionClock() => ReleaseTests.WithSession((main, session, clock, _) =>
    {
        Assert.Contains(Descendants<TextBlock>(main), t => t.IsVisible && t.FontSize >= 40 && t.Text == "60:00");
        session.BeginHold(new(TargetKind.Application, "pad"), "test");
        clock.UtcNow = clock.UtcNow.AddSeconds(30);
        session.Tick();
        Assert.Contains("180 秒", Control<TextBlock>(main, "GrantStatus").Text);
        session.Publish([new("lesson", DateTimeOffset.UnixEpoch, clock.UtcNow.AddMinutes(5), Title: "改期 #study")]);
        Assert.Equal("05:00", Control<TextBlock>(main, "Countdown").Text);
        Assert.Contains("改期", Control<TextBlock>(main, "EventSummary").Text);
    });

    internal sealed class PadWindows : Ytiv.Desktop.Applications.IWindows
    {
        public event Action? Switched;
        public nint Foreground { get; private set; }
        public void ForegroundPad()
        {
            Foreground = 1;
            Switched?.Invoke();
        }
        public Ytiv.Desktop.Applications.WindowInfo Inspect(nint handle) => new(1, -1, 1, @"C:\Synthetic\pad.exe");
        public bool Minimize(nint handle) { Foreground = 0; return true; }
        public bool Minimized(nint handle) => Foreground == 0;
        public bool Restore(nint handle) { Foreground = 1; return true; }
    }

    [InteractiveFact]
    public Task InterceptionProtectsDraftAndDismissesOnce() => ReleaseTests.WithSession((main, session, clock, store) =>
    {
        var p = session.Settings.Profiles[0] with { AppIds = [@"exe:C:\SYNTHETIC\PAD.EXE"] };
        session.Save(session.Settings with { Profiles = [p] });
        session.Publish([new("next", clock.UtcNow, clock.UtcNow.AddMinutes(5), Title: "#study")]);
        var pad = new PadWindows();
        using var guard = new Ytiv.Desktop.Applications.ForegroundGuard(session, pad);
        main.AttachGuard(guard);
        Modes(main).SelectedIndex = 0;
        var draft = Child(main, "EditProfile");
        pad.ForegroundPad();
        Assert.True(draft.IsVisible);
        Assert.Equal("学习", Control<TextBox>(draft, "ProfileName").Text);
        draft.Close();
        Assert.Null(Modes(main).SelectedItem);
        Assert.Contains("黑名单", Control<TextBlock>(main, "BlockInfo").Text);
        Assert.Contains("结束", Control<TextBlock>(main, "BlockInfo").Text);
        Click(main, "ContinueFocus");
        session.Tick();
        Assert.False(Control<Button>(main, "AllowApp").IsVisible);
        Assert.NotNull(guard.Blocked);
        pad.ForegroundPad();
        var dialog = Child(main, "AllowApp");
        Assert.Contains("PAD", Control<TextBlock>(dialog, "Heading").Text);
        Assert.False(Control<TextBox>(dialog, "TargetId").IsVisible);
    });

    [InteractiveFact]
    public Task ReopenWithDraftAndDeferredSite() => ReleaseTests.WithSession((main, session, clock, store) =>
    {
        var p = session.Settings.Profiles[0] with { Domains = ["example.org"], WebsiteMode = ListMode.Block };
        session.Save(session.Settings with { Profiles = [p] });
        session.Publish([new("next", clock.UtcNow, clock.UtcNow.AddHours(1), Title: "#study")]);
        using var tray = new Tray(main, session, () => { });
        var editor = Child(main, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "未保存";
        main.Close();
        tray.Open();
        Assert.True(main.IsVisible);
        Assert.True(editor.IsVisible);
        main.OpenRelease(new(TargetKind.Website, "example.org"));
        Assert.Equal("未保存", Control<TextBox>(editor, "ProfileName").Text);
        Assert.Single(main.OwnedWindows.Cast<Window>());
        editor.Close();
        var release = Assert.Single(main.OwnedWindows.Cast<Window>());
        Assert.Contains("example.org", Control<TextBlock>(release, "Heading").Text);
    });

    [InteractiveFact]
    public Task NoCalendarSourceStillAllowsTags() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        var picker = Child(editor, "PickCalendars");
        Assert.Contains("检查", Control<TextBlock>(picker, "Hint").Text);
        Click(picker, "Done");
        Assert.Null(editor.FindName("Calendars"));
        Assert.True(Control<TextBox>(editor, "Tags").IsEnabled);
    });

    [InteractiveFact]
    public Task CalendarMissingClientIsExplained() => InWindow((main, store) =>
    {
        var source = Child(Child(main, "Settings"), "ChooseSource");
        Assert.False(Control<Button>(source, "LoadCatalog").IsEnabled);
        Assert.Contains("客户端", Control<TextBlock>(source, "SourceNotice").Text);
    });

    private static Window InstalledPicker(Window editor)
    {
        var picker = Child(editor, "PickApps");
        var hint = Control<TextBlock>(picker, "Hint");
        var elapsed = System.Diagnostics.Stopwatch.StartNew();
        while (hint.Text.StartsWith("正在") && elapsed.Elapsed.TotalSeconds < 5)
        {
            Thread.Sleep(10);
            picker.Dispatcher.Invoke(() => { }, System.Windows.Threading.DispatcherPriority.ContextIdle);
        }
        Assert.DoesNotContain("正在", hint.Text);
        picker.UpdateLayout();
        return picker;
    }

    [InteractiveFact]
    public Task DetailShowsAppNameAndKeepsPathAvailable() => InWindow((main, _) =>
    {
        Modes(main).SelectedIndex = 0;
        var summary = Control<TextBlock>(main, "SavedRules");
        Assert.Contains("PAD", summary.Text);
        Assert.DoesNotContain("exe:", summary.Text);
        Assert.Contains(@"exe:C:\TEST\PAD.EXE", summary.ToolTip.ToString());
    }, store => store.Save(new([new("a", "测试") { AppIds = [@"exe:C:\TEST\PAD.EXE"] }])));

    [InteractiveFact]
    public Task InstalledPickerSeparatesIdentitiesAndShowsIcons() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        Control<TextBox>(editor, "ProfileName").Text = "测试";
        var picker = InstalledPicker(editor);
        var options = Control<StackPanel>(picker, "Choices").Children.Cast<CheckBox>().ToArray();
        Assert.Equal(3, options.Length);
        foreach (var option in options)
        {
            Assert.Contains((string)option.Tag, System.Windows.Automation.AutomationProperties.GetName(option));
            Assert.Contains(Descendants<Wpf.Ui.Controls.SymbolIcon>(option), icon => icon.Symbol == Wpf.Ui.Controls.SymbolRegular.Apps24);
            option.IsChecked = true;
            option.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        Click(picker, "Done");
        Assert.Equal(3, Control<StackPanel>(editor, "ChosenApps").Children.Count);
        Click(editor, "SaveProfile");
        Assert.Equal(options.Select(x => (string)x.Tag), store.Load().Profiles.Single().AppIds.AsEnumerable());
    }, installed: () => [new("Pad", @"exe:C:\A\pad.exe"), new("Pad", @"exe:D:\B\pad.exe"), new("Pad", "app:pad!App")]);

    [InteractiveFact]
    public Task FailedCatalogKeepsManualAppEntry() => InWindow((main, store) =>
    {
        var editor = Child(main, "CreateProfile");
        var picker = InstalledPicker(editor);
        Assert.Contains("浏览 EXE", Control<TextBlock>(picker, "Hint").Text);
        picker.Close();
        Control<TextBox>(editor, "ProfileName").Text = "测试";
        Control<TextBox>(editor, "Applications").Text = "legacy";
        Click(editor, "SaveProfile");
        Assert.Equal("legacy", store.Load().Profiles.Single().AppIds.Single());
    }, installed: () => throw new IOException());
}
