using System.Text;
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
    private string? titleId;

    internal SourceWindow(CloudManager? manager, Func<Source, CancellationToken, Task<Access>>? login,
        Func<Source, bool>? canConnect)
    {
        cloud = manager;
        this.canConnect = canConnect;
        signIn = login;
        InitializeComponent();
        Title = "Ytiv";
        Current.Text = $"当前来源　{cloud?.Current?.Source.ToString() ?? "未选择"}。确认使用前，原来源继续生效。";
        Provider.ItemsSource = Enum.GetValues<Source>();
        Provider.SelectedItem = cloud?.Current?.Source;
        Provider.SelectionChanged += (_, _) => ResetEditor();
        DateColumn.SelectionChanged += (_, _) => CheckMapping();
        MemoColumn.SelectionChanged += (_, _) => CheckMapping();
        DatabaseId.TextChanged += (_, _) => CheckConnection();
        NotionToken.PasswordChanged += (_, _) => CheckConnection();
        Closed += (_, _) =>
        {
            editing?.Cancel();
            editing?.Dispose();
            draft = null;
            NotionToken.Clear();
        };
        ResetEditor();
    }

    private void CheckConnection()
    {
        using var password = NotionToken.SecurePassword;
        LoadCatalog.IsEnabled = cloud != null && Provider.SelectedItem is Source source &&
            (cloud.Find(source) != null || canConnect?.Invoke(source) != false) &&
            (source != Source.Notion || DatabaseId.Text.Trim().Length > 0 &&
            (password.Length > 0 || cloud.Find(source) != null));
    }

    private void ResetEditor()
    {
        editing?.Cancel();
        editing?.Dispose();
        editing = new();
        draft = null;
        ResourcesList.IsEnabled = NotionFields.IsEnabled = true;
        titleId = null;
        NotionToken.Clear();
        DisconnectPrompt.Visibility = Visibility.Collapsed;
        SourceNotice.Text = "";
        Catalog.Visibility = Visibility.Collapsed;
        ResourcesList.ItemsSource = null;
        ApplySource.IsEnabled = false;
        NotionFields.Visibility = Visibility.Collapsed;
        var notion = Provider.SelectedItem is Source.Notion;
        NotionConfig.Visibility = notion ? Visibility.Visible : Visibility.Collapsed;
        ResourcesList.SelectionMode = notion ? SelectionMode.Single : SelectionMode.Multiple;
        var old = Provider.SelectedItem is Source source ? cloud?.Find(source) : null;
        NotionConfig.IsEnabled = true;
        DatabaseId.Text = old?.Database ?? "";
        CheckConnection();
        DisconnectSource.IsEnabled = old != null;
        LoadCatalog.Content = old == null ? "连接并读取目录" : "复用授权并修改选择";
        SourceNotice.Text = old == null ? "仅申请读取权限。" : "将核对目录并勾选已保存的资源。";
        if (!notion && Provider.SelectedItem != null && !LoadCatalog.IsEnabled)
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
        var request = editing;
        await Edit(async ct =>
        {
            NotionConfig.IsEnabled = false;
            LoadCatalog.IsEnabled = false;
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
            Catalog.Visibility = Visibility.Visible;
            ResourcesList.ItemsSource = result.Available;
            SourceNotice.Text = result.Available.Length == 0 ? "没有可读取的资源。" :
                result.Renamed ? "日历名称已更改，请检查模式中的名称规则。" : "确认使用后才会切换当前来源。";
            foreach (var resource in result.Available.Where(r => result.Previous?.Resources.Any(p => p.Id == r.Id) == true))
            {
                if (source == Source.Notion) ResourcesList.SelectedItem = resource;
                else ResourcesList.SelectedItems.Add(resource);
            }
        });
        if (IsVisible && editing == request)
        {
            NotionConfig.IsEnabled = draft == null;
            CheckConnection();
        }
    }

    private void CheckMapping()
    {
        ApplySource.IsEnabled = NotionFields.Visibility == Visibility.Visible && titleId != null &&
            DateColumn.SelectedValue is string && MemoColumn.SelectedValue is string;
    }

    private async void ResourceChanged(object sender, SelectionChangedEventArgs e)
    {
        ApplySource.IsEnabled = false;
        NotionFields.Visibility = Visibility.Collapsed;
        if (draft is not { } current || ResourcesList.SelectedItem is not Resource selected) return;
        if (current.Source != Source.Notion)
        {
            ApplySource.IsEnabled = true;
            return;
        }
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
            CheckMapping();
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
            ApplySource.IsEnabled = ResourcesList.IsEnabled = NotionFields.IsEnabled = false;
            await cloud!.Apply(current, ResourcesList.SelectedItems.Cast<Resource>().ToArray(), mapping, ct);
            if (!ct.IsCancellationRequested) Close();
        });
        if (IsVisible && draft == current)
            ApplySource.IsEnabled = ResourcesList.IsEnabled = NotionFields.IsEnabled = true;
    }

    private void Keep(object sender, RoutedEventArgs e) => DisconnectPrompt.Visibility = Visibility.Collapsed;

    private async void Disconnect(object sender, RoutedEventArgs e)
    {
        if (Provider.SelectedItem is not Source source) return;
        ResetEditor();
        if (sender == DisconnectSource)
        {
            DisconnectWarning.Text = $"断开 {source} 将移除本机授权和选择。若为当前来源，还会关闭自动专注。";
            DisconnectPrompt.Visibility = Visibility.Visible;
            KeepSource.Focus();
            return;
        }
        await Edit(_ =>
        {
            cloud!.Disconnect(source);
            Close();
            return Task.CompletedTask;
        });
    }
}
