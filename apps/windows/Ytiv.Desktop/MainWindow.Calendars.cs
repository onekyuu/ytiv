using System.Text;
using System.Windows;
using System.Windows.Controls;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public partial class MainWindow
{
    private CloudManager? cloud;
    private Func<Source, CancellationToken, Task<Access>>? signIn;
    private CancellationTokenSource? editing;
    private Draft? draft;
    private string? titleId;

    public void Attach(CloudManager manager, Func<Source, CancellationToken, Task<Access>> login)
    {
        cloud = manager;
        signIn = login;
        Provider.SelectionChanged += (_, _) => ResetEditor();
        Closed += (_, _) => editing?.Cancel();
        ResetEditor();
        CloudSummary();
    }

    private void CloudSummary()
    {
        if (cloud == null) return;
        CloudStatus.Text = cloud.Current is { } active
            ? $"当前 · {active.Source}  {string.Join("、", cloud.Names)}\n" +
                (session.Settings.LinkEnabled ? cloud.Status : "联动已关闭")
            : "尚未选择来源";
        RetryCleanup.Visibility = cloud.CleanupWarning.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (cloud.CleanupWarning.Length > 0 && (cloud.Current == null || !session.Settings.LinkEnabled))
            CloudStatus.Text += "\n" + cloud.CleanupWarning;
        ManualRefresh.IsEnabled = cloud.Current != null && session.Settings.LinkEnabled;
    }

    private void RetryCredentials(object sender, RoutedEventArgs e)
    {
        cloud?.RetryCleanup();
        CloudSummary();
    }

    private void ResetEditor()
    {
        editing?.Cancel();
        editing?.Dispose();
        editing = new();
        draft = null;
        titleId = null;
        NotionToken.Clear();
        SourceNotice.Text = "";
        ResourcesList.ItemsSource = null;
        ApplySource.IsEnabled = false;
        NotionFields.Visibility = Visibility.Collapsed;
        var notion = Provider.SelectedItem is Source.Notion;
        NotionConfig.Visibility = notion ? Visibility.Visible : Visibility.Collapsed;
        ResourcesList.SelectionMode = notion ? SelectionMode.Single : SelectionMode.Multiple;
        var old = Provider.SelectedItem is Source source ? cloud?.Find(source) : null;
        DatabaseId.IsEnabled = true;
        DatabaseId.Text = old?.Database ?? "";
        LoadCatalog.IsEnabled = Provider.SelectedItem != null;
        DisconnectSource.IsEnabled = old != null;
        LoadCatalog.Content = old == null ? "连接并读取目录" : "恢复连接并读取目录";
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
                ReconnectException => "请重新连接。Notion 需提供有效的只读令牌。",
                ReselectException => "请检查所选资源、数据库 ID、共享权限及属性类型。",
                System.IO.IOException or UnauthorizedAccessException => "请检查配置目录、文件占用及凭据权限。",
                _ => "操作未完成，请检查网络、授权及数据源后重试。"
            };
        }
    }

    private async void LoadSource(object sender, RoutedEventArgs e)
    {
        if (cloud == null || Provider.SelectedItem is not Source source) return;
        var database = source == Source.Notion ? DatabaseId.Text.Trim() : "";
        var secret = NotionToken.Password.Trim();
        ResetEditor();
        DatabaseId.Text = database;
        if (source == Source.Notion && database.Length == 0)
        {
            SourceNotice.Text = "请填写已共享的数据库 ID。";
            return;
        }
        await Edit(async ct =>
        {
            SourceNotice.Text = "正在验证连接并读取目录…";
            Task<Access> Login(CancellationToken token)
            {
                if (source != Source.Notion) return signIn!(source, token);
                if (secret.Length == 0) throw new ReconnectException();
                return Task.FromResult(new Access(secret, Encoding.UTF8.GetBytes(secret)));
            }
            var result = await cloud.Prepare(source, database, Login, ct);
            ct.ThrowIfCancellationRequested();
            draft = result;
            DatabaseId.IsEnabled = false;
            ResourcesList.ItemsSource = result.Available;
            SourceNotice.Text = result.Available.Length == 0 ? "没有可读取的资源。" :
                result.Renamed ? "日历名称已更改，请检查模式中的名称规则。" : "确认使用后才会切换当前来源。";
            foreach (var resource in result.Available.Where(r => result.Previous?.Resources.Any(p => p.Id == r.Id) == true))
            {
                if (source == Source.Notion) ResourcesList.SelectedItem = resource;
                else ResourcesList.SelectedItems.Add(resource);
            }
        });
    }

    private async void ResourceChanged(object sender, SelectionChangedEventArgs e)
    {
        ApplySource.IsEnabled = false;
        if (draft is not { } current || ResourcesList.SelectedItem is not Resource selected) return;
        if (current.Source != Source.Notion)
        {
            ApplySource.IsEnabled = true;
            return;
        }
        NotionFields.Visibility = Visibility.Collapsed;
        await Edit(async ct =>
        {
            var columns = await cloud!.Columns(current, selected, ct);
            if (ct.IsCancellationRequested || !Equals(ResourcesList.SelectedItem, selected)) return;
            titleId = columns.SingleOrDefault(c => c.Type == "title")?.Id;
            var old = current.Previous?.Resources[0].Id == selected.Id ? current.Previous.Mapping : null;
            DateColumn.ItemsSource = columns.Where(c => c.Type == "date");
            MemoColumn.ItemsSource = columns.Where(c => c.Type == "rich_text").Prepend(new("", "不使用备注", ""));
            DateColumn.SelectedValue = old?.Date;
            MemoColumn.SelectedValue = old?.Memo ?? "";
            NotionFields.Visibility = Visibility.Visible;
            ApplySource.IsEnabled = true;
            if (old != null && (DateColumn.SelectedItem == null || MemoColumn.SelectedItem == null))
                SourceNotice.Text = "属性已删除或类型改变，请重新选择。";
        });
    }

    private async void ConfirmSource(object sender, RoutedEventArgs e)
    {
        if (draft is not { } current) return;
        await Edit(async ct =>
        {
            BindingIds? mapping = null;
            if (current.Source == Source.Notion)
            {
                if (titleId == null || DateColumn.SelectedValue is not string date ||
                    MemoColumn.SelectedValue is not string memo) throw new ReselectException();
                mapping = new(titleId, date, memo == "" ? null : memo);
            }
            await cloud!.Apply(current, ResourcesList.SelectedItems.Cast<Resource>().ToArray(), mapping, ct);
            RestoreSelection();
        });
    }

    private void RestoreSelection()
    {
        Provider.SelectedItem = cloud?.Current?.Source;
        CalendarNames.ItemsSource = cloud?.Names;
        LinkEnabled.IsChecked = session.Settings.LinkEnabled;
        ResetEditor();
        CloudSummary();
    }

    private void CancelSwitch(object sender, RoutedEventArgs e) => RestoreSelection();

    private async void Disconnect(object sender, RoutedEventArgs e)
    {
        if (Provider.SelectedItem is not Source source) return;
        ResetEditor();
        await Edit(_ =>
        {
            cloud!.Disconnect(source);
            RestoreSelection();
            return Task.CompletedTask;
        });
    }

    private async void RefreshCloud(object sender, RoutedEventArgs e)
    {
        if (cloud != null) await cloud.Refresh();
        CloudSummary();
    }
}
