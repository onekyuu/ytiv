using System.Windows.Automation;
using Ytiv.Desktop.Applications;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using Ytiv.Core;

namespace Ytiv.Desktop;

public partial class ProfileEditor : DesktopWindow
{
    private readonly DesktopSession session;
    private readonly FocusProfile profile;
    internal string? SavedId { get; private set; }

    private readonly Func<AppChoice[]> installed;

    internal ProfileEditor(DesktopSession session, FocusProfile? source, Func<AppChoice[]> installed)
    {
        this.session = session;
        this.installed = installed;
        profile = source ?? new FocusProfile(Guid.NewGuid().ToString("N"), "");
        InitializeComponent();
        EditorTitle.Text = source == null ? "新建模式" : "编辑模式";
        Title = "Ytiv";
        SnapshotHint.Visibility = session.Decision.Current?.Profile.Id == profile.Id ? Visibility.Visible : Visibility.Collapsed;
        Enabled.IsChecked = profile.IsEnabled;
        ProfileName.Text = profile.Name;
        Tags.Text = string.Join(" ", profile.Tags);
        Domains.Text = string.Join(", ", profile.Domains);
        AllowedPages.Text = string.Join(Environment.NewLine, profile.AllowedPages);
        calendars = [.. profile.Calendars];
        apps = [.. profile.AppIds];
        SetPolicy(AppPolicy, profile.ApplicationMode);
        SetPolicy(SitePolicy, profile.WebsiteMode);
        SitePolicy.SelectionChanged += (_, _) => ValidateDraft();
        RenderEntries();
        AddHandler(TextBox.TextChangedEvent, new TextChangedEventHandler((_, _) => ValidateDraft()));
        Loaded += (_, _) => ProfileName.Focus();
    }

    private List<string> calendars;
    private readonly List<string> apps;
    private readonly Dictionary<string, string> names = [];

    private static void SetPolicy(ListBox list, ListMode mode)
    {
        list.ItemsSource = new Dictionary<ListMode, string>
        {
            [ListMode.Unrestricted] = "不限制", [ListMode.Allow] = "白名单", [ListMode.Block] = "黑名单"
        };
        list.SelectedValuePath = "Key";
        list.DisplayMemberPath = "Value";
        list.SelectedValue = mode;
        list.SelectionChanged += (_, args) =>
        {
            if (list.SelectedItem == null && args.RemovedItems.Count > 0)
                list.SelectedItem = args.RemovedItems[0];
        };
    }

    private static IEnumerable<string> Split(string text) =>
        System.Text.RegularExpressions.Regex.Split(text, @"[,，、\s]+").Where(s => s.Length > 0);

    private void ChooseCalendars(object sender, RoutedEventArgs e)
    {
        var picker = new ChoiceWindow(session.Settings.Calendars?.Active?.Resources.Select(r => r.Name) ?? [], calendars);
        Present(picker, sender);
        picker.Closed += (_, _) =>
        {
            if (picker.Selection == null) return;
            calendars = picker.Selection;
            RenderEntries();
        };
    }

    private void ChooseApps(object sender, RoutedEventArgs e)
    {
        var picker = new ChoiceWindow(false, installed);
        Present(picker, sender);
        picker.Closed += (_, _) =>
        {
            if (picker.Selection == null) return;
            foreach (var id in picker.Selection)
            {
                names[id] = picker.Names[id];
                if (!apps.Contains(id)) apps.Add(id);
            }
            RenderEntries();
        };
    }

    private void Browse(object sender, RoutedEventArgs e)
    {
        var picker = new Microsoft.Win32.OpenFileDialog { Filter = "应用程序|*.exe", Multiselect = true };
        if (picker.ShowDialog(this) != true) return;
        bool rejected = false;
        foreach (var path in picker.FileNames)
        {
            if (AppCatalog.Browse(path) is not { } item) rejected = true;
            else if (!apps.Contains(item.Id)) apps.Add(item.Id);
        }
        RenderEntries();
        if (rejected) AppWarning.Text = "部分应用无法识别，请重选。";
    }

    private void RenderEntries()
    {
        ChosenCalendars.Children.Clear();
        ChosenApps.Children.Clear();
        foreach (var name in calendars) AddRow(ChosenCalendars, calendars, name);
        foreach (var id in apps) AddRow(ChosenApps, apps, id);
        ValidateDraft();
    }

    private void AddRow(Panel panel, List<string> entries, string id)
    {
        var row = new DockPanel { Margin = new Thickness(0, 6, 0, 0), ToolTip = id };
        var remove = new Wpf.Ui.Controls.Button
        {
            Tag = id, Appearance = Wpf.Ui.Controls.ControlAppearance.Transparent,
            Icon = new Wpf.Ui.Controls.SymbolIcon(Wpf.Ui.Controls.SymbolRegular.SubtractCircle24)
        };
        AutomationProperties.SetName(remove, "移除 " + id);
        remove.Click += (_, _) =>
        {
            entries.Remove(id);
            RenderEntries();
        };
        DockPanel.SetDock(remove, Dock.Right);
        row.Children.Add(remove);
        var label = id;
        if (panel == ChosenApps)
        {
            row.Children.Add(AppPresentation.Icon(id));
            label = names.GetValueOrDefault(id) ?? AppPresentation.Name(id);
        }
        row.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(row);
    }

    private FocusProfile? ValidateDraft()
    {
        var policy = (ListMode)SitePolicy.SelectedValue;
        PageRules.Visibility = policy == ListMode.Allow ? Visibility.Visible : Visibility.Collapsed;
        var draft = profile with
        {
            Name = ProfileName.Text.Trim(),
            IsEnabled = Enabled.IsChecked == true,
            Calendars = [.. calendars],
            Tags = Tags.Text == string.Join(" ", profile.Tags) ? profile.Tags : [.. Split(Tags.Text)],
            Domains = [.. Split(Domains.Text.ToLowerInvariant())],
            AllowedPages = policy == ListMode.Allow
                ? [.. AllowedPages.Text.Split(['\r', '\n'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)
                    .Select(page => AllowedPage.Normalize(page) ?? page)]
                : profile.AllowedPages,
            AppIds = [.. apps, .. Applications.Text.Split(['\r', '\n'], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)],
            ApplicationMode = (ListMode)AppPolicy.SelectedValue,
            WebsiteMode = policy
        };
        var missing = draft.AppIds.Any(id => id.StartsWith("exe:") && !File.Exists(id[4..]));
        AppWarning.Text = missing ? "路径失效，请移除旧标识并重选应用。" : "";
        var valid = draft.IsValid;
        SaveProfile.IsEnabled = valid;
        Issue.Text = valid ? "" : draft.Name.Length == 0 ? "请输入模式名称。" :
            "请检查重复项、标签和域名。标签以 # 开头，域名不能包含协议或路径。" +
            (policy == ListMode.Allow ? "允许的页面请每行填写一个有效的 HTTP 或 HTTPS 网址，不含登录凭据。" : "");
        return valid ? draft : null;
    }

    private void Save(object sender, RoutedEventArgs e)
    {
        if (ValidateDraft() is not { } draft) return;
        var settings = session.Settings;
        var profiles = settings.Profiles;
        try
        {
            session.Save(settings with
            {
                Profiles = profiles.Contains(profile) ? profiles.Replace(profile, draft) : profiles.Add(draft)
            });
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            Issue.Text = "未能写入。请检查配置文件、占用或目录权限后重试。";
            return;
        }
        SavedId = draft.Id;
        Close();
    }
}
