using System.Windows;
using System.Windows.Controls;
using Ytiv.Desktop.Applications;

namespace Ytiv.Desktop;

public partial class MainWindow
{
    private async void LoadApplications(object sender, RoutedEventArgs e)
    {
        var button = (Button)sender;
        button.IsEnabled = false;
        Message.Text = "正在读取应用…";
        try
        {
            var items = await Task.Run(AppCatalog.Installed);
            AppChoices.ItemsSource = items;
            Message.Text = items.Length == 0 ? "没有可识别的应用，请浏览 EXE。" : "";
        }
        catch (Exception)
        {
            Message.Text = "无法读取应用目录，请浏览 EXE。";
        }
        finally { button.IsEnabled = true; }
    }

    private void AddApplication(object sender, RoutedEventArgs e) => AppendChoice(AppChoices.SelectedItem as AppChoice);

    private void BrowseApplication(object sender, RoutedEventArgs e)
    {
        var picker = new Microsoft.Win32.OpenFileDialog { Filter = "应用程序|*.exe" };
        if (picker.ShowDialog(this) == true) AppendChoice(AppCatalog.Browse(picker.FileName));
    }

    private void AppendChoice(AppChoice? choice)
    {
        if (choice == null) { Message.Text = "请选择可识别的应用。"; return; }
        Applications.Text = string.Join(Environment.NewLine, Entries(Applications.Text, ['\n']).Append(choice.Id).Distinct());
        Message.Text = "";
    }

    private void CheckApplications(object sender, TextChangedEventArgs e)
    {
        var missing = Entries(Applications.Text, ['\n']).Where(id =>
            id.StartsWith("exe:", StringComparison.Ordinal) && !System.IO.File.Exists(id[4..]));
        AppWarning.Text = string.Join(Environment.NewLine, missing.Select(id => $"路径失效，请重选 · {id}"));
    }

    private ForegroundGuard? guard;
    public void AttachGuard(ForegroundGuard value)
    {
        guard = value;
        guard.Notice += UpdateBlock;
        session.Changed += UpdateBlock;
        Closed += (_, _) =>
        {
            value.Notice -= UpdateBlock;
            session.Changed -= UpdateBlock;
        };
        UpdateBlock();
    }

    private void UpdateBlock()
    {
        Coverage.Text = guard?.Warning;
        var target = guard?.Blocked;
        BlockActions.Visibility = target == null ? Visibility.Collapsed : Visibility.Visible;
        if (target == null) return;
        BlockInfo.Text = $"{session.Status} · 已切离 {target.Value}";
        ReturnApp.IsEnabled = session.HasGrant(target);
        AllowApp.IsEnabled = !ReturnApp.IsEnabled;
    }

    private void AllowBlocked(object sender, RoutedEventArgs e)
    {
        if (guard?.Blocked is { } target) OpenRelease(target);
    }

    private void ReturnBlocked(object sender, RoutedEventArgs e)
    {
        if (guard?.ReturnToWindow() != true) Message.Text = "无法恢复原窗口，请从任务栏手动返回。";
    }
}
