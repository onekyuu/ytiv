using System.IO;
using System.Windows;
using Ytiv.Desktop.Distribution;

namespace Ytiv.Desktop;

public partial class ChromeWindow : DesktopWindow
{
    private ChromeIntegration? integration;
    private string BrowserName => Browser.SelectedIndex == 1 ? "Edge" : "Chrome";

    internal ChromeWindow(ChromeIntegration? chrome, ChromeIntegration? edge = null)
    {
        InitializeComponent();
        Browser.SelectionChanged += (_, _) => SelectBrowser(Browser.SelectedIndex == 1 ? edge : chrome);
        SelectBrowser(chrome);
    }

    private void SelectBrowser(ChromeIntegration? chrome)
    {
        integration = chrome;
        Removal.Visibility = Visibility.Collapsed;
        var address = Browser.SelectedIndex == 1 ? "edge://extensions" : "chrome://extensions";
        Instructions.Text = $"在 {BrowserName} 打开 {address}，开启开发人员模式，加载解压缩的扩展并选择下方目录。更新后请重新加载 Ytiv。";
        var privacy = Browser.SelectedIndex == 1 ? "InPrivate" : "无痕";
        CoverageHint.Text = $"每个配置需单独加载。请在扩展详情中允许{privacy}访问。网站限制期间超过 10 秒未同步，{BrowserName} 可能暂时受限。";
        Repair.IsEnabled = RemoveIntegration.IsEnabled = ShowFolder.IsEnabled = CopyPath.IsEnabled = chrome != null;
        IntegrationMessage.Text = chrome == null ? "请使用完整安装版。" : chrome.RegistrationStatus;
    }

    private void Remove(object sender, RoutedEventArgs e) => Removal.Visibility = Visibility.Visible;
    private void Keep(object sender, RoutedEventArgs e) => Removal.Visibility = Visibility.Collapsed;

    private void Folder(object sender, RoutedEventArgs e)
    {
        if (integration == null) return;
        try
        {
            if (sender == CopyPath)
            {
                Clipboard.SetText(integration.Export);
                IntegrationMessage.Text = "已复制扩展文件夹路径。";
            }
            else if (Directory.Exists(integration.Export))
                System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(integration.Export) { UseShellExecute = true });
            else IntegrationMessage.Text = "请先启用或修复集成。";
        }
        catch (Exception error) when (error is System.ComponentModel.Win32Exception or System.Runtime.InteropServices.COMException or IOException or UnauthorizedAccessException)
        {
            IntegrationMessage.Text = "操作未完成，请检查剪贴板及导出目录后重试。";
        }
    }

    private void InstallChrome(object sender, RoutedEventArgs e)
    {
        if (integration == null) return;
        try
        {
            Removal.Visibility = Visibility.Collapsed;
            if (sender == ConfirmRemoval)
            {
                integration.Remove();
                IntegrationMessage.Text = $"已移除集成。请在各 {BrowserName} 配置中手动移除扩展。";
                return;
            }
            integration.Enable();
            IntegrationMessage.Text = "已注册本机宿主。加载或重新加载 " + integration.Export;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or System.Security.SecurityException)
        {
            IntegrationMessage.Text = $"请核对 {BrowserName} 注册和 {integration.Export}。保留冲突文件，备份并确认归属后重试。";
        }
    }
}
