using System.Collections.Immutable;
using System.IO;
using System.Windows.Input;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using Ytiv.Core;

namespace Ytiv.Desktop;

public partial class MainWindow : DesktopWindow
{
    private readonly DesktopSession session;
    private readonly LoginStartup? startup;
    public Func<Applications.AppChoice[]> InstalledApplications { get; init; } = Applications.AppCatalog.Installed;

    public MainWindow(DesktopSession session, LoginStartup? startup = null)
    {
        this.session = session;
        this.startup = startup;
        InitializeComponent();
        CommandBindings.Add(new(MoveEarlier, (_, _) => Reorder(Profiles.SelectedIndex, Profiles.SelectedIndex - 1)));
        session.Changed += RefreshStatus;
        Closed += (_, _) => session.Changed -= RefreshStatus;
        SizeChanged += (_, _) => Sidebar.Width = new GridLength(Math.Clamp(ActualWidth * 0.26, 180, 300));
        RefreshSettings();
    }

    private FocusProfile? Selected => Profiles.SelectedItem as FocusProfile;
    private FocusProfile? deletion;

    private void RefreshSettings(string? selectedId = null)
    {
        RefreshStatus();
        RecoveryPanel.Visibility = session.NeedsRecovery ? Visibility.Visible : Visibility.Collapsed;
        Workspace.IsEnabled = !session.NeedsRecovery;
        Profiles.ItemsSource = session.Settings.Profiles;
        Profiles.SelectedItem = session.Settings.Profiles.FirstOrDefault(p => p.Id == selectedId);
        ShowDetail();
        if (Selected != null) Profiles.ScrollIntoView(Selected);
    }

    private Cloud.CloudManager? cloud;
    internal Func<Cloud.Source, CancellationToken, Task<Cloud.Access>>? SignIn { get; private set; }
    internal Func<Cloud.Source, bool>? CanConnect { get; private set; }
    internal Distribution.ChromeIntegration? Integration { get; private set; }
    public Func<FocusNotification, string?> SendNotification { get; init; } = notice => notice.Show();
    internal string NotificationIssue { get; set; } = "";
    private Browser.BrowserSession? browser;

    public void Attach(Cloud.CloudManager manager, Func<Cloud.Source, CancellationToken, Task<Cloud.Access>> login,
        Func<Cloud.Source, bool>? canConnect = null)
    {
        cloud = manager;
        SignIn = login;
        CanConnect = canConnect;
    }

    internal Distribution.ChromeIntegration? EdgeIntegration { get; private set; }
    public void AttachIntegration(Distribution.ChromeIntegration chrome, Distribution.ChromeIntegration? edge = null)
    {
        Integration = chrome;
        EdgeIntegration = edge;
    }
    public void AttachBrowser(Browser.BrowserSession value) => browser = value;

    internal string BrowserSummary =>
        DescribeBrowser("Chrome", Integration, browser?.Chrome, "无痕") + "\n\n" +
        DescribeBrowser("Microsoft Edge", EdgeIntegration, browser?.Edge, "InPrivate");

    private string DescribeBrowser(string name, Distribution.ChromeIntegration? files,
        Browser.BrowserSession.Connection? link, string privacy)
    {
        var registration = files?.RegistrationStatus ?? "未配置本机宿主";
        var summary = $"{name} · {registration}\n";
        if (link == null || !link.Enabled) return summary + "集成未启用。";
        var elapsed = session.Clock.Elapsed;
        if (link.Monitoring.Keys.Any(id => link.Restricts(id, elapsed))) summary += "超过 10 秒未同步，暂时限制此浏览器。\n";
        if (link.LastSync is not { } last) return summary + (link.Probed ? "探测成功，等待规则同步。" : "尚未收到规则同步。");
        var time = session.Clock.UtcNow - (elapsed - last);
        var status = link.Connected(elapsed) ? "已连接" : "已断开";
        return summary + $"{status} · 最近同步 {time.ToLocalTime():HH:mm:ss} · 最近配置{privacy}" +
            (link.Incognito ? "已授权" : "未授权");
    }

    private void OpenSettings(object sender, RoutedEventArgs e)
    {
        var settings = new SettingsWindow(this, session, startup, cloud);
        Present(settings, sender);
        settings.Closed += (_, _) => ResumeStatus();
    }

    private void Welcome()
    {
        if (session.Settings.GuideDismissed || session.Decision.Current != null || session.NeedsRecovery || !IsEnabled) return;
        var guide = new WelcomeWindow();
        Present(guide);
        guide.Closed += (_, _) =>
        {
            TryUpdate(() => session.Save(session.Settings with { GuideDismissed = true }), Selected?.Id);
            if (guide.Action == WelcomeAction.Calendar) OpenSettings(Settings, new RoutedEventArgs());
            if (guide.Action == WelcomeAction.Chrome) Present(new ChromeWindow(Integration, EdgeIntegration), Settings);
        };
    }

    private void Recover(object sender, RoutedEventArgs e) =>
        TryUpdate(() => session.Recover(sender == RestoreBackup));

    private void TryUpdate(Action update, string? selectedId = null)
    {
        try
        {
            update();
            Message.Text = "";
            RefreshSettings(selectedId);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            Message.Text = "操作失败。请检查配置、备份及文件夹权限，原配置未被覆盖。";
            ToggleProfile.IsChecked = Selected?.IsEnabled;
        }
    }

    private void StatusClick(object sender, RoutedEventArgs e) => Profiles.SelectedItem = null;
    private void SelectProfile(object sender, RoutedEventArgs e) => ShowDetail();

    private void ShowDetail()
    {
        CancelDeletion();
        var profile = Selected;
        Detail.Visibility = profile == null ? Visibility.Collapsed : Visibility.Visible;
        StatusView.Visibility = profile == null ? Visibility.Visible : Visibility.Collapsed;
        CurrentStatus.Appearance = profile == null ? Wpf.Ui.Controls.ControlAppearance.Primary :
            Wpf.Ui.Controls.ControlAppearance.Transparent;
        if (profile == null) return;
        Detail.ScrollToTop();
        ProfileTitle.Text = profile.Name;
        EnabledLabel.Text = profile.IsEnabled ? "已启用" : "已停用";
        ToggleProfile.IsChecked = profile.IsEnabled;
        var triggers = new List<string>();
        if (!profile.Calendars.IsEmpty) triggers.Add("日历　" + string.Join("、", profile.Calendars));
        if (!profile.Tags.IsEmpty) triggers.Add("标签　" + string.Join("  ", profile.Tags));
        TriggerSummary.Text = triggers.Count == 0 ? "未设置触发条件" : string.Join("\n", triggers);
        ShowRules(SavedRules, profile);
    }

    private static void ShowRules(TextBlock view, FocusProfile profile)
    {
        if (ReferenceEquals(view.Tag, profile)) return;
        view.Tag = profile;
        var apps = profile.AppIds.Select(AppPresentation.Name).ToArray();
        var labels = apps.Distinct().Count() == apps.Length ? apps : profile.AppIds.ToArray();
        var sites = profile.WebsiteMode == ListMode.Allow ? profile.Domains.Concat(profile.AllowedPages) : profile.Domains;
        view.Text = $"应用 · {Describe(profile.ApplicationMode, labels)}\n网站 · {Describe(profile.WebsiteMode, sites)}";
        view.ToolTip = profile.AppIds.IsEmpty ? null : string.Join("\n", profile.AppIds);
    }

    private void PrepareMenu(object sender, RoutedEventArgs e)
    {
        var row = (ListBoxItem)sender;
        var menu = new ContextMenu();
        void Add(string header, RoutedEventHandler action)
        {
            var item = new MenuItem { Header = header, DataContext = row.DataContext };
            item.Click += action;
            menu.Items.Add(item);
        }
        if (row.DataContext is not FocusProfile profile) return;
        Add("编辑", EditProfileClick);
        Add("复制", Copy);
        Add(profile.IsEnabled ? "停用" : "启用", Toggle);
        Add("上移", (_, _) => MoveBy(profile, -1));
        Add("下移", (_, _) => MoveBy(profile, 1));
        menu.Items.Add(new Separator());
        Add("删除…", Delete);
        row.ContextMenu = menu;
    }

    private void MoveBy(FocusProfile profile, int offset)
    {
        var index = Profiles.Items.IndexOf(profile);
        Reorder(index, index + offset);
    }

    private FocusProfile? Target(object sender) =>
        sender is MenuItem item ? item.DataContext as FocusProfile : Selected;

    private void SaveProfiles(ImmutableArray<FocusProfile> profiles, string? selectedId) =>
        TryUpdate(() => session.Save(session.Settings with { Profiles = profiles }), selectedId);

    private void Create(object sender, RoutedEventArgs e) => OpenEditor(null, sender);
    private void EditProfileClick(object sender, RoutedEventArgs e) => OpenEditor(Target(sender), sender);

    private void OpenEditor(FocusProfile? source, object origin)
    {
        var editor = new ProfileEditor(session, source, InstalledApplications);
        Present(editor, origin);
        editor.Closed += (_, _) =>
        {
            if (editor.SavedId is { } id) RefreshSettings(id);
            ResumeStatus();
        };
    }

    private void Copy(object sender, RoutedEventArgs e)
    {
        if (Target(sender) is not { } source) return;
        var copy = source with { Id = Guid.NewGuid().ToString("N"), Name = source.Name + " 副本", IsEnabled = false };
        SaveProfiles(session.Settings.Profiles.Add(copy), copy.Id);
    }

    private void Toggle(object sender, RoutedEventArgs e)
    {
        if (Target(sender) is not { } source) return;
        SaveProfiles(session.Settings.Profiles.Replace(source, source with { IsEnabled = !source.IsEnabled }), Selected?.Id);
    }

    private void Delete(object sender, RoutedEventArgs e)
    {
        if (Target(sender) is not { } profile) return;
        deletion = profile;
        DeleteText.Text = $"将删除「{profile.Name}」及其独立名单。";
        DeletePrompt.Visibility = Visibility.Visible;
        CancelDelete.Focus();
    }

    private void CancelDeletion()
    {
        deletion = null;
        DeletePrompt.Visibility = Visibility.Collapsed;
    }

    private void CancelDeletion(object sender, RoutedEventArgs e) => CancelDeletion();

    private void ConfirmDeletion(object sender, RoutedEventArgs e)
    {
        if (deletion == null) return;
        var remaining = session.Settings.Profiles.Remove(deletion);
        SaveProfiles(remaining, Selected?.Id == deletion.Id ? remaining.FirstOrDefault()?.Id : Selected?.Id);
    }

    public static readonly RoutedCommand MoveEarlier = new(nameof(MoveEarlier), typeof(MainWindow));

    protected override void OnPreviewKeyDown(System.Windows.Input.KeyEventArgs e)
    {
        base.OnPreviewKeyDown(e);
        if (!IsEnabled || !Workspace.IsEnabled || e.Handled) return;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (Keyboard.Modifiers == ModifierKeys.Control && key == Key.N)
            Create(CreateProfile, e);
        else if (Keyboard.Modifiers == ModifierKeys.Control && key == Key.OemComma)
            OpenSettings(Settings, e);
        else if (Keyboard.Modifiers == ModifierKeys.Alt)
        {
            switch (key)
            {
                case Key.A when Selected == null: Request(this, e); break;
                case Key.E when Selected == null: End(this, e); break;
                case Key.N: Create(this, e); break;
                case Key.C: Copy(this, e); break;
                case Key.T: Toggle(this, e); break;
                case Key.U: MoveEarlier.Execute(null, this); break;
                case Key.D: Reorder(Profiles.SelectedIndex, Profiles.SelectedIndex + 1); break;
                default: return;
            }
        }
        else return;
        e.Handled = true;
    }
    private void End(object sender, RoutedEventArgs e) => ShowRelease(null, true);
    private void Request(object sender, RoutedEventArgs e) => ShowRelease(null, false);

    private (AccessTarget Target, string Event, string Profile)? deferredRequest;

    public void OpenRelease(AccessTarget target) => ShowRelease(target, false);

    private bool Restricted(AccessTarget target)
    {
        if (session.Decision.Current is not { } focus || session.HasGrant(target)) return false;
        return target.Kind == TargetKind.Website
            ? FocusProfile.IsCanonicalDomain(target.Value) && !focus.Profile.PermitsWebsite(target.Value)
            : !string.IsNullOrWhiteSpace(target.Value) && (!focus.Profile.Permits(target.Value) || browser?.Restricts(target.Value) == true);
    }

    private void ShowRelease(AccessTarget? target, bool end)
    {
        if (session.Decision.Current is not { } current || target != null && !Restricted(target)) return;
        var open = OwnedWindows.OfType<ReleaseWindow>().FirstOrDefault();
        if (!IsEnabled && open == null)
        {
            if (target != null) deferredRequest = (target, current.Event.Id, current.Profile.Id);
            return;
        }
        open?.Close();
        Reveal();
        Present(new ReleaseWindow(session, target, end, Restricted));
    }

    private void ResumeStatus()
    {
        if (!IsEnabled || !IsVisible) return;
        if (pendingBlock && guard?.Blocked != null) Reveal();
        pendingBlock = false;
        var request = deferredRequest;
        deferredRequest = null;
        if (request is { } entry && session.Decision.Current is { } current &&
            entry.Event == current.Event.Id && entry.Profile == current.Profile.Id) OpenRelease(entry.Target);
    }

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
        SaveProfiles(profiles.RemoveAt(from).Insert(to, profiles[from]), Selected?.Id);
    }

    private void PlanManual(object sender, RoutedEventArgs e)
    {
        var dialog = new ManualFocusWindow(session);
        Present(dialog, sender);
        dialog.Closed += (_, _) => ResumeStatus();
    }

    private void CancelManual(object sender, RoutedEventArgs e) => session.CancelManualReservation();

    private void RefreshStatus()
    {
        var current = session.Decision.Current;
        var plan = session.Manual;
        var available = session.Settings.Profiles.Any(p => p.IsEnabled);
        ManualFocus.IsEnabled = plan == null && current == null && available;
        ManualFocus.Visibility = plan != null && !session.IsManual ? Visibility.Collapsed : Visibility.Visible;
        CancelReservation.Visibility = plan != null && !session.ManualStarted ? Visibility.Visible : Visibility.Collapsed;
        ManualStatus.Text = session.IsManual ? "手动专注进行中" :
            plan != null ? $"{plan.Profile.Name} · {plan.Event.Start.ToLocalTime():MM-dd HH:mm} – {plan.Event.End.ToLocalTime():MM-dd HH:mm} · " +
                (current == null ? "已预约，退出后取消" : "日历专注优先，等待空档") :
            current != null ? "日历专注进行中，结束后可新建手动专注。" :
            session.ManualNotice ?? (available ? "立即开始或预约一次专注，无需日历。" : "请先创建或启用一个专注模式。");
        Idle.Visibility = current == null ? Visibility.Visible : Visibility.Collapsed;
        AccessPanel.Visibility = current == null ? Visibility.Collapsed : Visibility.Visible;
        if (current == null)
        {
            var settings = session.Settings;
            var message = "当前没有匹配的日程。可用日历名称或 #标签 设置触发条件。";
            if (!settings.LinkEnabled) message = "开启日历联动，让日程自动切换专注模式。";
            else if (settings.Calendars?.Active == null) message = "请先连接日历。";
            else if (cloud is { LastSuccess: null } || cloud?.HasIssue == true) message = cloud.Status;
            IdleMessage.Text = message;
            IdleSettings.Visibility = !settings.LinkEnabled || settings.Calendars?.Active == null ||
                cloud?.HasIssue == true ? Visibility.Visible : Visibility.Collapsed;
            return;
        }
        var item = current.Event;
        EventSummary.Text = item.Title;
        StatusText.Text = $"{current.Profile.Name}　·　{item.Start.ToLocalTime():HH:mm} – {item.End.ToLocalTime():HH:mm}";
        Countdown.Text = session.Countdown;
        EndTime.Text = item.End.ToLocalTime().ToString("HH:mm");
        Offline.Visibility = cloud?.OfflineEnd == null ? Visibility.Collapsed : Visibility.Visible;
        Offline.Content = $"离线限制最迟解除 {cloud?.OfflineEnd?.ToLocalTime():HH:mm} · 检查连接";
        GrantStatus.Text = string.Join("\n", session.ActiveGrants.OrderBy(t => t.Value).Select(target =>
        {
            var seconds = (session.GrantDeadline(target) - session.Clock.Elapsed)?.TotalSeconds ?? 0;
            return $"{target.Value}　已放行 · 剩余 {Math.Max(0, Math.Ceiling(seconds))} 秒";
        }));
        GrantStatus.Visibility = GrantStatus.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        ShowRules(RulesSummary, current.Profile);
    }

    private static string Describe(ListMode mode, IEnumerable<string> list) => mode switch
    {
        ListMode.Block => "黑名单  " + string.Join("、", list),
        ListMode.Allow => "白名单  " + string.Join("、", list),
        _ => "不限制  " + string.Join("、", list)
    };

    public void OpenStatus()
    {
        if (!IsEnabled)
        {
            Window active = this;
            while (true)
            {
                if (!active.IsVisible) active.Show();
                if (active.WindowState == WindowState.Minimized) active.WindowState = WindowState.Normal;
                if (active.OwnedWindows.Count == 0) break;
                active = active.OwnedWindows[0];
            }
            if (ShowActivated) active.Activate();
            return;
        }
        Reveal();
        Welcome();
    }

    private void Reveal()
    {
        Profiles.SelectedItem = null;
        StatusView.ScrollToTop();
        Show();
        if (WindowState == WindowState.Minimized)
            WindowState = WindowState.Normal;
        if (ShowActivated)
            Activate();
    }
}
