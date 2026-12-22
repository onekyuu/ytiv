using System.Windows;
using System.Windows.Controls;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public partial class SourceWindow : DesktopWindow
{
    private readonly CloudManager? cloud;
    private readonly Func<Source, bool>? canConnect;
    private readonly Func<Source, CancellationToken, Task<Access>>? signIn;
    private CancellationTokenSource? editing;
    private Draft? draft;
    private Source Selected => (Source)Provider.SelectedItem;

    internal SourceWindow(CloudManager? manager, Func<Source, CancellationToken, Task<Access>>? login,
        Func<Source, bool>? canConnect)
    {
        cloud = manager;
        this.canConnect = canConnect;
        signIn = login;
        InitializeComponent();
        Title = "Ytiv";
        Provider.ItemsSource = Enum.GetValues<Source>();
        Provider.SelectedItem = cloud?.Current?.Source ?? Source.Google;
        Provider.SelectionChanged += (_, _) => ResetEditor();
        Current.Text = cloud?.Current == null ? "尚未连接日历。" : $"确认使用前，当前来源 {cloud.Current.Source} 继续生效。";
        Closed += (_, _) =>
        {
            editing?.Cancel();
            editing?.Dispose();
            draft = null;
            DavPassword.Clear();
        };
        ResetEditor();
    }

    private void CheckConnection()
    {
        LoadCatalog.IsEnabled = cloud != null &&
            (Selected == Source.CalDAV || cloud.Find(Selected) != null || canConnect?.Invoke(Selected) != false);
    }

    private void Replace(object sender, RoutedEventArgs e) => ResetEditor(replace: true);

    private void ResetEditor(bool replace = false)
    {
        editing?.Cancel();
        editing?.Dispose();
        editing = new();
        draft = null;
        DisconnectPrompt.Visibility = Visibility.Collapsed;
        Catalog.Visibility = Visibility.Collapsed;
        ResourcesList.ItemsSource = null;
        ApplySource.IsEnabled = false;
        var old = cloud?.Find(Selected);
        DavPassword.Clear();
        var dav = Selected == Source.CalDAV;
        DavInterval.Visibility = dav ? Visibility.Visible : Visibility.Collapsed;
        DavForm.IsEnabled = true;
        DavForm.Visibility = dav && (old == null || replace) ? Visibility.Visible : Visibility.Collapsed;
        ReplaceCredentials.Visibility = dav && old != null && !replace ? Visibility.Visible : Visibility.Collapsed;
        CheckConnection();
        DisconnectSource.IsEnabled = old != null;
        LoadCatalog.Content = old == null || replace ? "连接并读取目录" : "复用授权并修改选择";
        SourceNotice.Text = old == null || replace ? "只读访问。确认后在本机保护凭据。" : "将核对目录并勾选已保存的日历。";
        if (!dav && !LoadCatalog.IsEnabled)
            SourceNotice.Text = "Google 客户端授权配置不完整，请检查本机覆盖设置或安装已配置的版本。";
    }

    private async Task Edit(Func<CancellationToken, Task> action)
    {
        if (editing == null) return;
        var ct = editing.Token;
        try { await action(ct); }
        catch (Exception error)
        {
            if (ct.IsCancellationRequested) return;
            SourceNotice.Text = error switch
            {
                MissingClientException => error.Message,
                OperationCanceledException => "操作取消或超时，原选择保留。",
                ReconnectException when Selected == Source.CalDAV => "请重新填写 CalDAV 地址、用户名和专用密码。",
                ReconnectException => "请重新连接 Google 日历。",
                ArgumentException when Selected == Source.CalDAV => "请检查 HTTPS 服务器地址、用户名和专用密码。",
                InvalidOperationException when Selected == Source.CalDAV => "CalDAV 响应不完整，请检查地址和服务兼容性。",
                ReselectException => "请检查访问权限和所选日历。",
                System.IO.IOException or UnauthorizedAccessException => "请检查配置目录、文件占用及凭据权限。",
                _ => "操作未完成，请检查网络及日历授权后重试。"
            };
        }
    }

    private async void LoadSource(object sender, RoutedEventArgs e)
    {
        if (cloud == null) return;
        var source = Selected;
        var request = editing;
        var entering = DavForm.Visibility == Visibility.Visible;
        draft = null;
        ApplySource.IsEnabled = false;
        Catalog.Visibility = Visibility.Collapsed;
        DisconnectPrompt.Visibility = Visibility.Collapsed;
        await Edit(async ct =>
        {
            LoadCatalog.IsEnabled = false;
            DavForm.IsEnabled = false;
            SourceNotice.Text = "正在验证连接并读取目录…";
            Task<Access> Login(CancellationToken token)
            {
                if (source == Source.Google) return signIn!(source, token);
                if (!entering) throw new ReconnectException();
                var account = new CalDavAccount(DavServer.Text, DavUsername.Text, DavPassword.Password);
                return Task.FromResult(account.Authorize());
            }
            var result = await cloud.Prepare(source, Login, ct, replace: entering);
            ct.ThrowIfCancellationRequested();
            if (source == Source.CalDAV)
            {
                DavPassword.Clear();
                DavForm.Visibility = Visibility.Collapsed;
                ReplaceCredentials.Visibility = Visibility.Visible;
            }
            draft = result;
            Catalog.Visibility = Visibility.Visible;
            ResourcesList.ItemsSource = result.Available;
            SourceNotice.Text = result.Available.Length == 0 ? "没有可读取的日历。" :
                result.Renamed ? "日历名称已更改，请检查模式中的名称规则。" : "请选择要读取的日历，确认后生效。";
            foreach (var resource in result.Available.Where(r => result.Previous?.Resources.Any(p => p.Id == r.Id) == true))
                ResourcesList.SelectedItems.Add(resource);
        });
        if (IsVisible && editing == request)
        {
            DavForm.IsEnabled = true;
            if (draft == null || source == Source.Google) CheckConnection();
        }
    }

    private void ResourceChanged(object sender, SelectionChangedEventArgs e) =>
        ApplySource.IsEnabled = draft != null && ResourcesList.SelectedItems.Count > 0;

    private async void ConfirmSource(object sender, RoutedEventArgs e)
    {
        if (draft is not { } current) return;
        await Edit(ct =>
        {
            cloud!.Apply(current, ResourcesList.SelectedItems.Cast<Resource>().ToArray(), ct);
            Close();
            return Task.CompletedTask;
        });
    }

    private void Keep(object sender, RoutedEventArgs e) => DisconnectPrompt.Visibility = Visibility.Collapsed;

    private async void Disconnect(object sender, RoutedEventArgs e)
    {
        ResetEditor();
        if (sender == DisconnectSource)
        {
            DisconnectWarning.Text = $"断开 {Selected} 将移除本机授权和选择。" +
                (cloud?.Current?.Source == Selected ? "自动专注也将关闭。" : "");
            DisconnectPrompt.Visibility = Visibility.Visible;
            KeepSource.Focus();
            return;
        }
        await Edit(_ =>
        {
            cloud!.Disconnect(Selected);
            Close();
            return Task.CompletedTask;
        });
    }
}
