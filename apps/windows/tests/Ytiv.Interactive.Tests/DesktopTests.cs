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
        var button = Control<Button>(window, name);
        Assert.True(button.IsEnabled);
        button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
    }

    private static Task InWindow(Action<MainWindow, SettingsStore> check, Action<SettingsStore>? seed = null) =>
        OnDesktop(() =>
        {
            var folder = Directory.CreateTempSubdirectory("ytiv-ui-");
            var store = new SettingsStore(folder.FullName);
            seed?.Invoke(store);
            var window = new MainWindow(new DesktopSession(store)) { ShowActivated = false, ShowInTaskbar = false };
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
        Control<TabControl>(window, "Workspace").SelectedIndex = 1;
        window.UpdateLayout();
        return Control<ListBox>(window, "Profiles");
    }

    private static FocusProfile Selected(ListBox list) => Assert.IsType<FocusProfile>(list.SelectedItem);

    [InteractiveFact]
    public Task CreateProfilePersistsSelection() => InWindow((window, store) =>
    {
        var list = Modes(window);
        Click(window, "CreateProfile");
        Assert.Equal(Selected(list).Id, Assert.Single(new SettingsStore(
            Path.GetDirectoryName(store.FilePath)!).Load().Profiles).Id);
    });

    [InteractiveFact]
    public Task DuplicateIsDisabledWithANewIdentity() => InWindow((window, store) =>
    {
        var list = Modes(window);
        Click(window, "CreateProfile");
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
        Click(window, "CreateProfile");
        Click(window, "CopyProfile");
        Control<TextBox>(window, "ProfileName").Text = "面试";
        Control<TextBox>(window, "Tags").Text = "#jp";
        Control<TextBox>(window, "Calendars").Text = "日语学习";
        Control<TextBox>(window, "Applications").Text = "pad";
        Control<TextBox>(window, "Domains").Text = "Example.org";
        Control<ComboBox>(window, "SitePolicy").SelectedIndex = 2;
        Click(window, "SaveProfile");
        var saved = store.Load().Profiles;
        Assert.Empty(saved[0].Tags);
        Assert.Equal("面试", Selected(list).Name);
        Assert.Equal("#jp", Assert.Single(saved[1].Tags));
        Assert.Equal("日语学习", Assert.Single(saved[1].Calendars));
        Assert.Equal("pad", Assert.Single(saved[1].AppIds));
        Assert.Equal("example.org", Assert.Single(saved[1].Domains));
        Assert.Equal(ListMode.Allow, saved[1].WebsiteMode);
    });

    [InteractiveFact]
    public Task TogglePersistsAfterReload() => InWindow((window, store) =>
    {
        var list = Modes(window);
        Click(window, "CreateProfile");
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
        Click(window, "CreateProfile");
        Click(window, "CreateProfile");
        var second = Selected(list);
        window.UpdateLayout();
        var source = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(1);
        var handle = Assert.Single(Descendants<Thumb>(source));
        handle.RaiseEvent(new DragCompletedEventArgs(0, -source.ActualHeight, false));
        Assert.Equal(second.Id, store.Load().Profiles[0].Id);
        Assert.Equal(0, list.SelectedIndex);
        Click(window, "MoveDown");
        Assert.Equal(second.Id, store.Load().Profiles[1].Id);
    });

    [InteractiveFact]
    public Task DeleteOnlySelectedProfileAfterConfirmation() => InWindow((window, store) =>
    {
        var list = Modes(window);
        Click(window, "CreateProfile");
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
        Control<TabControl>(window, "Workspace").SelectedIndex = 2;
        Control<TextBox>(window, "Minutes").Text = "5";
        Control<CheckBox>(window, "LinkEnabled").IsChecked = true;
        Click(window, "SavePreferences");
        var settings = new DesktopSession(store).Settings;
        Assert.Equal(5, settings.TemporaryAccessMinutes);
        Assert.True(settings.LinkEnabled);
    });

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
        store.Save(new([profile], LinkEnabled: true));
        var clock = new Clock();
        var session = new DesktopSession(store, clock);
        var window = new MainWindow(session) { ShowActivated = false, ShowInTaskbar = false };
        var tray = new Tray(window, session, () => { });
        try
        {
            window.Show();
            session.Publish([new("lesson", clock.UtcNow.AddSeconds(1), clock.UtcNow.AddSeconds(121), "学习", "合成练习")]);
            window.Close();
            Assert.False(window.IsVisible);
            clock.UtcNow = clock.UtcNow.AddSeconds(1);
            session.Tick();
            Assert.Contains("学习", tray.Status);
            Assert.Contains("02:00", tray.Status);
            tray.Open();
            Assert.True(window.IsVisible);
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

    [InteractiveFact]
    public Task LoginControlDefaultsOffWithoutRegistryAccess() => InWindow((window, store) =>
    {
        Control<TabControl>(window, "Workspace").SelectedIndex = 2;
        var login = Control<CheckBox>(window, "Login");
        Assert.False(login.IsChecked);
        Assert.False(login.IsEnabled);
    });

    [InteractiveFact]
    public Task CalendarControlsOfferSingleSourceAndNameSuggestions() => InWindow((window, store) =>
    {
        Assert.Equal(3, Control<ComboBox>(window, "Provider").Items.Count);
        Assert.Empty(Control<ComboBox>(window, "CalendarNames").Items);
        Assert.Equal(SelectionMode.Multiple, Control<ListBox>(window, "ResourcesList").SelectionMode);
        Assert.False(Control<Button>(window, "ApplySource").IsEnabled);
    });

    private sealed class DirectoryResponse : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            Task.FromResult(new HttpResponseMessage { Content = new StringContent(
                """{"items":[{"id":"one","summary":"学习"},{"id":"two","summary":"工作"}]}""") });
    }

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
            Control<ComboBox>(window, "Provider").SelectedItem = Source.Google;
            Click(window, "LoadCatalog");
            var list = Control<ListBox>(window, "ResourcesList");
            Assert.Equal(2, list.Items.Count);
            list.SelectedIndex = 1;
            Click(window, "ApplySource");
            Assert.Equal("工作", Assert.Single(store.Load().Calendars!.Active!.Resources).Name);
            Assert.Equal("工作", Control<ComboBox>(window, "CalendarNames").Items[0]);
            Control<ComboBox>(window, "Provider").SelectedItem = Source.Notion;
            Assert.Equal(SelectionMode.Single, list.SelectionMode);
            Click(window, "CancelSource");
            Assert.Equal(Source.Google, manager.Current?.Source);
            Click(window, "DisconnectSource");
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
            Control<TabControl>(window, "Workspace").SelectedIndex = 3;
            var path = Path.Combine(folder.FullName, "credentials", id + ".bin");
            using (File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                Click(window, "DisconnectSource");
                Assert.Contains("待清理", Control<TextBlock>(window, "CloudStatus").Text);
            }
            Click(window, "RetryCleanup");
            Assert.False(File.Exists(path));
            Assert.DoesNotContain("待清理", Control<TextBlock>(window, "CloudStatus").Text);
        }
        finally { window.Close(); folder.Delete(true); }
    });

    [InteractiveFact]
    public Task SkipAndReopenGuideWithoutChrome() => InWindow((window, store) =>
    {
        var guide = Control<FrameworkElement>(window, "Guide");
        Assert.True(guide.IsVisible);
        Click(window, "SkipGuide");
        Assert.False(guide.IsVisible);
        Assert.Equal(1, Control<TabControl>(window, "Workspace").SelectedIndex);
        Assert.False(store.Load().LinkEnabled);
        Assert.Null(store.Load().Calendars);
        Click(window, "ShowGuide");
        Assert.True(guide.IsVisible);
        Click(window, "GuideChrome");
        Assert.True(Control<TabItem>(window, "ChromeTab").IsSelected);
    });
}
