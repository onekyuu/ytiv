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

    internal SourceWindow(CloudManager? manager, Func<Source, CancellationToken, Task<Access>>? login,
        Func<Source, bool>? canConnect)
    {
        cloud = manager;
        this.canConnect = canConnect;
        signIn = login;
        InitializeComponent();
        Title = "Ytiv";
        Current.Text = cloud?.Current == null ? "尚未连接 Google 日历。" : "确认使用前，当前选择继续生效。";
        Closed += (_, _) =>
        {
            editing?.Cancel();
            editing?.Dispose();
            draft = null;
        };
        ResetEditor();
    }

    private void CheckConnection()
    {
        LoadCatalog.IsEnabled = cloud != null &&
            (cloud.Find(Source.Google) != null || canConnect?.Invoke(Source.Google) != false);
    }

    private void ResetEditor()
    {
        editing?.Cancel();
        editing?.Dispose();
        editing = new();
        draft = null;
        DisconnectPrompt.Visibility = Visibility.Collapsed;
        Catalog.Visibility = Visibility.Collapsed;
        ResourcesList.ItemsSource = null;
        ApplySource.IsEnabled = false;
        var old = cloud?.Find(Source.Google);
        CheckConnection();
        DisconnectSource.IsEnabled = old != null;
        LoadCatalog.Content = old == null ? "连接并读取目录" : "复用授权并修改选择";
        SourceNotice.Text = old == null ? "仅申请读取权限。" : "将核对目录并勾选已保存的日历。";
        if (!LoadCatalog.IsEnabled)
            SourceNotice.Text = "未配置桌面客户端 ID。请按 Windows 开发说明配置后重启。";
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
                MissingClientException => "请先按 Windows 开发说明配置桌面客户端 ID。",
                OperationCanceledException => "操作取消或超时，原选择保留。",
                ReconnectException => "请重新连接 Google 日历。",
                ReselectException => "请检查访问权限和所选日历。",
                System.IO.IOException or UnauthorizedAccessException => "请检查配置目录、文件占用及凭据权限。",
                _ => "操作未完成，请检查网络及日历授权后重试。"
            };
        }
    }

    private async void LoadSource(object sender, RoutedEventArgs e)
    {
        if (cloud == null) return;
        ResetEditor();
        var request = editing;
        await Edit(async ct =>
        {
            LoadCatalog.IsEnabled = false;
            SourceNotice.Text = "正在验证连接并读取目录…";
            var result = await cloud.Prepare(Source.Google, token => signIn!(Source.Google, token), ct);
            ct.ThrowIfCancellationRequested();
            draft = result;
            Catalog.Visibility = Visibility.Visible;
            ResourcesList.ItemsSource = result.Available;
            SourceNotice.Text = result.Available.Length == 0 ? "没有可读取的日历。" :
                result.Renamed ? "日历名称已更改，请检查模式中的名称规则。" : "请选择要读取的日历，确认后生效。";
            foreach (var resource in result.Available.Where(r => result.Previous?.Resources.Any(p => p.Id == r.Id) == true))
                ResourcesList.SelectedItems.Add(resource);
        });
        if (IsVisible && editing == request) CheckConnection();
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
            DisconnectWarning.Text = "断开 Google 日历将移除本机授权和选择，并关闭自动专注。";
            DisconnectPrompt.Visibility = Visibility.Visible;
            KeepSource.Focus();
            return;
        }
        await Edit(_ =>
        {
            cloud!.Disconnect(Source.Google);
            Close();
            return Task.CompletedTask;
        });
    }
}
