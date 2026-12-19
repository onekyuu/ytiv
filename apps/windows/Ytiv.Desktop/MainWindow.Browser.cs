using System.IO;
using System.Windows;
using Ytiv.Desktop.Distribution;

namespace Ytiv.Desktop;

public partial class MainWindow
{
    private ChromeIntegration? integration;

    internal void AttachIntegration(ChromeIntegration chrome)
    {
        integration = chrome;
        IntegrationMessage.Text = "启用后选择「加载未打包的扩展程序」，并指定 " + chrome.Export;
    }

    private void InstallChrome(object sender, RoutedEventArgs e)
    {
        if (integration == null) return;
        try
        {
            if (sender == RemoveIntegration)
            {
                integration.Remove();
                IntegrationMessage.Text = "已移除集成。请在各 Chrome 配置中手动移除扩展。";
                return;
            }
            integration.Enable();
            IntegrationMessage.Text = "已注册本机宿主。加载或重新加载 " + integration.Export;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or System.Security.SecurityException)
        {
            IntegrationMessage.Text = $"请核对 {ChromeIntegration.HostName} 注册和 {integration.Export}。保留冲突文件，备份并确认归属后重试。";
        }
    }
}
