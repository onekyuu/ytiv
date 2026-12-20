using Ytiv.Core;
using System.IO;
using System.Collections.Immutable;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace Ytiv.Desktop;

public partial class MainWindow : Window
{
    private readonly DesktopSession session;

    private readonly LoginStartup? startup;

    public MainWindow(DesktopSession session, LoginStartup? startup = null)
    {
        this.session = session;
        this.startup = startup;
        InitializeComponent();
        Provider.ItemsSource = Enum.GetValues<Cloud.Source>();
        Login.IsEnabled = startup != null;
        Login.IsChecked = startup?.Enabled ?? false;
        session.Changed += RefreshStatus;
        Closed += (_, _) => session.Changed -= RefreshStatus;
        RefreshSettings();
    }

    private void RefreshSettings()
    {
        RefreshStatus();
        RecoveryPanel.Visibility = session.NeedsRecovery ? Visibility.Visible : Visibility.Collapsed;
        Guide.Visibility = session.NeedsRecovery || session.Settings.GuideDismissed
            ? Visibility.Collapsed : Visibility.Visible;
        Workspace.IsEnabled = !session.NeedsRecovery;
        Minutes.Text = session.Settings.TemporaryAccessMinutes.ToString();
        EndNotifications.IsChecked = session.Settings.EndNotifications;
        NotificationSound.IsChecked = session.Settings.NotificationSound;
        SwitchNotifications.IsChecked = session.Settings.SwitchNotifications;
        LinkEnabled.IsChecked = session.Settings.LinkEnabled;
        CalendarNames.ItemsSource = session.Settings.Calendars?.Active?.Resources.Select(r => r.Name).Distinct();
        Provider.SelectedItem = session.Settings.Calendars?.Selected;
        Profiles.ItemsSource = session.Settings.Profiles;
        Profiles.SelectedIndex = Math.Min(selectedIndex, Profiles.Items.Count - 1);
        ShowEditor();
    }

    private void ReopenGuide(object sender, RoutedEventArgs e) => Guide.Visibility = Visibility.Visible;

    private void DismissGuide(object sender, RoutedEventArgs e)
    {
        TryUpdate(() => session.Save(session.Settings with { GuideDismissed = true }));
        if (session.Settings.GuideDismissed)
            Workspace.SelectedIndex = sender == SkipGuide ? 1 : sender == GuideChrome ? Workspace.Items.IndexOf(ChromeTab) : 3;
    }

    private void Recover(object sender, RoutedEventArgs e) =>
        TryUpdate(() => session.Recover(sender == RestoreBackup));

    private void TryUpdate(Action update)
    {
        try
        {
            update();
            Message.Text = "";
            RefreshSettings();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            Message.Text = "操作失败。请检查配置、备份及文件夹权限，原配置未被覆盖。";
        }
    }

    private void End(object sender, RoutedEventArgs e) => ShowRelease(null);

    public void OpenRelease(AccessTarget target) => ShowRelease(target);

    private void ShowRelease(AccessTarget? target)
    {
        if (session.Decision.Current == null)
            return;
        if (!IsVisible || WindowState == WindowState.Minimized)
            OpenStatus();
        foreach (var open in OwnedWindows.OfType<ReleaseWindow>().ToArray())
            open.Close();
        new ReleaseWindow(session, target) { Owner = this, ShowActivated = ShowActivated }.Show();
    }

    private int selectedIndex;

    private void Create(object sender, RoutedEventArgs e) =>
        Append(new FocusProfile(Guid.NewGuid().ToString("N"), $"模式 {Profiles.Items.Count + 1}"));

    private void Append(FocusProfile profile) => TryUpdate(() =>
    {
        var settings = session.Settings;
        session.Save(settings with { Profiles = settings.Profiles.Add(profile) });
        selectedIndex = settings.Profiles.Length;
    });

    private void Copy(object sender, RoutedEventArgs e)
    {
        if (Profiles.SelectedItem is FocusProfile source)
            Append(source with { Id = Guid.NewGuid().ToString("N"), Name = source.Name + " 副本", IsEnabled = false });
    }

    private void SelectProfile(object sender, RoutedEventArgs e) => ShowEditor();

    private void ShowEditor()
    {
        ConfirmDelete.Visibility = Visibility.Collapsed;
        var profile = Profiles.SelectedItem as FocusProfile;
        EmptyHint.Visibility = profile == null ? Visibility.Visible : Visibility.Collapsed;
        Editor.Visibility = profile == null ? Visibility.Collapsed : Visibility.Visible;
        MoveUp.IsEnabled = Profiles.SelectedIndex > 0;
        MoveDown.IsEnabled = profile != null && Profiles.SelectedIndex < Profiles.Items.Count - 1;
        CopyProfile.IsEnabled = profile != null;
        if (profile == null)
            return;
        selectedIndex = Profiles.SelectedIndex;
        ToggleProfile.Content = profile.IsEnabled ? "停用(_T)" : "启用(_T)";
        ProfileName.Text = profile.Name;
        Tags.Text = string.Join(" ", profile.Tags);
        Calendars.Text = string.Join(Environment.NewLine, profile.Calendars);
        Applications.Text = string.Join(Environment.NewLine, profile.AppIds);
        Domains.Text = string.Join(Environment.NewLine, profile.Domains);
        AppPolicy.SelectedIndex = (int)profile.ApplicationMode;
        SitePolicy.SelectedIndex = (int)profile.WebsiteMode;
    }

    private static ImmutableArray<string> Entries(string text, char[]? separators = null) =>
        [.. text.Split(separators, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)];

    private void Save(object sender, RoutedEventArgs e)
    {
        if (Profiles.SelectedItem is not FocusProfile source)
            return;
        var updated = source with
        {
            Name = ProfileName.Text.Trim(),
            Tags = Entries(Tags.Text),
            Calendars = Entries(Calendars.Text, ['\n']),
            AppIds = Entries(Applications.Text, ['\n']),
            Domains = Entries(Domains.Text.ToLowerInvariant(), ['\n']),
            ApplicationMode = (ListMode)AppPolicy.SelectedIndex,
            WebsiteMode = (ListMode)SitePolicy.SelectedIndex
        };
        if (!updated.IsValid)
        {
            Message.Text = "请检查名称、标签、域名和重复项。标签以 # 开头，不能包含分隔标点。域名不能包含协议或路径。";
            return;
        }
        ReplaceSelected(updated);
    }

    private void ReplaceSelected(FocusProfile updated) => TryUpdate(() =>
    {
        var settings = session.Settings;
        session.Save(settings with { Profiles = settings.Profiles.SetItem(selectedIndex, updated) });
    });

    private void Toggle(object sender, RoutedEventArgs e)
    {
        if (Profiles.SelectedItem is FocusProfile source)
            ReplaceSelected(source with { IsEnabled = !source.IsEnabled });
    }

    private void Move(object sender, RoutedEventArgs e) =>
        Reorder(selectedIndex, selectedIndex + (sender == MoveUp ? -1 : 1));

    private void FinishDrag(object sender, DragCompletedEventArgs e)
    {
        if (e.Canceled || ItemsControl.ContainerFromElement(Profiles, (Thumb)sender) is not ListBoxItem row)
            return;
        int from = Profiles.ItemContainerGenerator.IndexFromContainer(row);
        double y = row.TranslatePoint(new Point(0, row.ActualHeight / 2 + e.VerticalChange), Profiles).Y;
        int to = Profiles.Items.Count - 1;
        for (int i = 0; i < Profiles.Items.Count; i++)
        {
            var item = (ListBoxItem)Profiles.ItemContainerGenerator.ContainerFromIndex(i);
            if (y < item.TranslatePoint(new Point(0, item.ActualHeight), Profiles).Y)
            {
                to = i;
                break;
            }
        }
        Reorder(from, to);
    }

    private void Reorder(int from, int to)
    {
        var settings = session.Settings;
        var profiles = settings.Profiles;
        if (from == to || from < 0 || to < 0 || to >= profiles.Length)
            return;
        TryUpdate(() =>
        {
            session.Save(settings with { Profiles = profiles.RemoveAt(from).Insert(to, profiles[from]) });
            selectedIndex = to;
        });
    }

    private void Delete(object sender, RoutedEventArgs e)
    {
        if (sender == DeleteProfile)
        {
            ConfirmDelete.Visibility = Visibility.Visible;
            return;
        }
        var settings = session.Settings;
        TryUpdate(() => session.Save(settings with { Profiles = settings.Profiles.RemoveAt(selectedIndex) }));
    }

    private void TestNotification(object sender, RoutedEventArgs e)
    {
        var test = new FocusNotification("Ytiv 测试通知", "专注结束时，你会在这里收到提醒。",
            NotificationSound.IsChecked == true);
        ReminderIssue.Text = test.Show() ?? "";
    }

    private void SaveGeneral(object sender, RoutedEventArgs e)
    {
        if (!int.TryParse(Minutes.Text, out int minutes) || minutes <= 0)
        {
            Message.Text = "请输入大于零的整数分钟。";
            return;
        }
        TryUpdate(() => session.Save(session.Settings with
        {
            TemporaryAccessMinutes = minutes,
            EndNotifications = EndNotifications.IsChecked == true,
            NotificationSound = NotificationSound.IsChecked == true,
            SwitchNotifications = SwitchNotifications.IsChecked == true,
            LinkEnabled = LinkEnabled.IsChecked == true
        }));
    }

    private void RefreshStatus()
    {
        CloudSummary();
        StatusText.Text = session.Status;
        var current = session.Decision.Current;
        AccessPanel.Visibility = current == null ? Visibility.Collapsed : Visibility.Visible;
        var allowed = session.ActiveGrants;
        GrantStatus.Text = allowed.Count == 0 ? "" : "已临时放行  " + string.Join("、", allowed.Select(t => t.Value));
        EventSummary.Text = current == null ? "没有正在进行的专注日程" :
            $"{current.Event.Title}  ·  {current.Event.Start.ToLocalTime():HH:mm} – {current.Event.End.ToLocalTime():HH:mm}";
        RulesSummary.Text = current?.Profile is { } p
            ? $"应用 · {Describe(p.ApplicationMode, p.AppIds)}\n网站 · {Describe(p.WebsiteMode, p.Domains)}"
            : "未施加限制";
    }

    private static string Describe(ListMode mode, IEnumerable<string> list) => mode switch
    {
        ListMode.Block => "黑名单  " + string.Join("、", list),
        ListMode.Allow => "白名单  " + string.Join("、", list),
        _ => "不限制"
    };

    public void OpenStatus()
    {
        Workspace.SelectedIndex = 0;
        Show();
        if (WindowState == WindowState.Minimized)
            WindowState = WindowState.Normal;
        if (ShowActivated)
            Activate();
    }

    private void SetLogin(object sender, RoutedEventArgs e)
    {
        if (startup == null)
            return;
        Message.Text = startup.SetEnabled(Login.IsChecked == true)
            ? "" : "登录启动设置失败。请检查路径、权限或系统的启动应用设置。";
        Login.IsChecked = startup.Enabled;
    }

    private void Request(object sender, RoutedEventArgs e)
    {
        if (session.Decision.Current?.Profile is not { } profile)
            return;
        var value = TargetId.Text.Trim();
        bool site = TargetType.SelectedIndex == 1;
        if (site)
            value = value.TrimEnd('.').ToLowerInvariant();
        if (value.Length == 0 || (site && !FocusProfile.IsCanonicalDomain(value)))
        {
            Message.Text = "请输入应用标识或完整主机名，不含协议和路径。";
            return;
        }
        if (site ? profile.PermitsWebsite(value) : profile.Permits(value))
        {
            Message.Text = "该目标未被当前名单限制。";
            return;
        }
        Message.Text = "";
        OpenRelease(new(site ? TargetKind.Website : TargetKind.Application, value));
    }

    private void AddCalendar(object sender, RoutedEventArgs e)
    {
        if (CalendarNames.SelectedItem is string name)
            Calendars.Text = string.Join(Environment.NewLine, Entries(Calendars.Text, ['\n']).Append(name).Distinct());
    }
}
