using System.IO;
using System.Windows;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public partial class SettingsWindow : DesktopWindow
{
    private readonly MainWindow main;
    private readonly DesktopSession session;
    private readonly LoginStartup? startup;
    private readonly CloudManager? cloud;
    private static readonly int[] Presets = [1, 3, 5, 10];

    internal SettingsWindow(MainWindow main, DesktopSession session, LoginStartup? startup, CloudManager? cloud)
    {
        this.main = main;
        this.session = session;
        this.startup = startup;
        this.cloud = cloud;
        InitializeComponent();
        Title = "Ytiv";
        var minutes = session.Settings.TemporaryAccessMinutes;
        Duration.ItemsSource = Presets.Select(n => $"{n} 分钟").Append("自定义");
        Duration.SelectedIndex = Presets.Contains(minutes) ? Array.IndexOf(Presets, minutes) : Presets.Length;
        Minutes.Text = minutes.ToString();
        Duration.SelectionChanged += (_, _) => ValidateMinutes();
        Minutes.TextChanged += (_, _) => ValidateMinutes();
        ValidateMinutes();
        Login.IsEnabled = startup != null;
        Login.IsChecked = startup?.Enabled ?? false;
        Refresh();
        session.Changed += Refresh;
        Closed += (_, _) => session.Changed -= Refresh;
    }

    private void Refresh()
    {
        var settings = session.Settings;
        EndNotifications.IsChecked = settings.EndNotifications;
        NotificationSound.IsChecked = settings.NotificationSound;
        SwitchNotifications.IsChecked = settings.SwitchNotifications;
        var active = settings.Calendars?.Active;
        LinkEnabled.IsEnabled = active != null;
        LinkEnabled.IsChecked = settings.LinkEnabled;
        CloudStatus.Text = active == null ? "请先连接日历。" :
            $"{active.Source} · {string.Join("、", active.Resources.Select(r => r.Name))}\n" +
            (settings.LinkEnabled ? cloud?.Status : "自动专注已关闭");
        if (cloud?.RetryAt is { } retry) CloudStatus.Text += $"\n下次重试 {retry.ToLocalTime():HH:mm:ss}";
        if (cloud?.OfflineEnd is { } end) CloudStatus.Text += $"\n离线限制最迟解除 {end.ToLocalTime():HH:mm}";
        if (cloud?.CleanupWarning.Length > 0 && (active == null || !settings.LinkEnabled))
            CloudStatus.Text += "\n" + cloud.CleanupWarning;
        RetryCleanup.Visibility = cloud?.CleanupWarning.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        ManualRefresh.Visibility = active != null && settings.LinkEnabled ? Visibility.Visible : Visibility.Collapsed;
        ManualRefresh.IsEnabled = cloud?.CanRefresh == true;
        ChooseSource.Content = cloud?.NeedsReconnect == true ? "重新连接日历…" : "选择日历来源…";
        BrowserStatus.Text = main.BrowserSummary;
        ReminderIssue.Text = main.NotificationIssue;
    }

    private bool Save(DesktopSettings settings)
    {
        try
        {
            session.Save(settings);
            ValidateMinutes();
            return true;
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            Issue.Text = "未能保存。请检查配置文件或目录权限。";
            Refresh();
            return false;
        }
    }

    private void Preference(object sender, RoutedEventArgs e)
    {
        var current = session.Settings;
        if (sender == LinkEnabled && current.Calendars?.Active != null)
            Save(current with { LinkEnabled = LinkEnabled.IsChecked == true });
        if (sender == EndNotifications) Save(current with { EndNotifications = EndNotifications.IsChecked == true });
        if (sender == SwitchNotifications) Save(current with { SwitchNotifications = SwitchNotifications.IsChecked == true });
        if (sender == NotificationSound) Save(current with { NotificationSound = NotificationSound.IsChecked == true });
    }

    private int ValidateMinutes()
    {
        var index = Duration.SelectedIndex;
        var custom = index == Presets.Length;
        Minutes.Visibility = custom ? Visibility.Visible : Visibility.Collapsed;
        int.TryParse(Minutes.Text, out var value);
        if (!custom) value = index >= 0 ? Presets[index] : 0;
        SavePreferences.IsEnabled = value > 0;
        Issue.Text = value > 0 ? "" : "请填写正整数分钟数。";
        return value;
    }

    private void Finish(object sender, RoutedEventArgs e)
    {
        var minutes = ValidateMinutes();
        var settings = session.Settings;
        if (minutes > 0 && (minutes == settings.TemporaryAccessMinutes ||
            Save(settings with { TemporaryAccessMinutes = minutes }))) Close();
    }

    private void SetLogin(object sender, RoutedEventArgs e)
    {
        if (startup == null) return;
        if (startup.SetEnabled(Login.IsChecked == true)) ValidateMinutes();
        else Issue.Text = "登录启动设置失败。请检查路径、权限或系统启动项。";
        Login.IsChecked = startup.Enabled;
    }

    private void TestNotification(object sender, RoutedEventArgs e)
    {
        main.NotificationIssue = main.SendNotification(new FocusNotification("Ytiv 测试通知", "专注结束时，你会在这里收到提醒。",
            session.Settings.NotificationSound)) ?? "";
        Refresh();
    }

    private void RetryCredentials(object sender, RoutedEventArgs e)
    {
        cloud?.RetryCleanup();
        Refresh();
    }

    private async void RefreshCloud(object sender, RoutedEventArgs e)
    {
        if (cloud == null) return;
        ManualRefresh.IsEnabled = false;
        await cloud.Refresh();
        Refresh();
    }

    private void Sources(object sender, RoutedEventArgs e)
    {
        var source = new SourceWindow(cloud, main.SignIn, main.CanConnect);
        Present(source, sender);
        source.Closed += (_, _) => Refresh();
    }

    private void Chrome(object sender, RoutedEventArgs e)
    {
        var chrome = new ChromeWindow(main.Integration, main.EdgeIntegration);
        Present(chrome, sender);
        chrome.Closed += (_, _) => Refresh();
    }

    private void ReopenGuide(object sender, RoutedEventArgs e)
    {
        var guide = new WelcomeWindow();
        Present(guide, sender);
        guide.Closed += (_, _) =>
        {
            if (guide.Action == WelcomeAction.Chrome) Chrome(ChromeSetup, e);
            if (guide.Action == WelcomeAction.Calendar) ChooseSource.Focus();
        };
    }
}
