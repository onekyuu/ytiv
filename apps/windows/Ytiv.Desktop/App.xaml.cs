using System.Windows;
using System.Net.Http;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public partial class App : Application
{
    private readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false })
        { Timeout = TimeSpan.FromSeconds(15) };
    private SystemMonitor? monitor;
    private Applications.DesktopWindows? windows;
    private Applications.ForegroundGuard? guard;
    private Browser.PipeListener? listener;
    private Tray? tray;
    private SingleInstance? instance;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // 仅用于核对单文件中的窗口、主题和图标资源，不启动任何用户集成。
        if (e.Args is ["--verify-ui"])
        {
            var folder = System.IO.Directory.CreateTempSubdirectory("ytiv-verify-");
            var preview = new MainWindow(new DesktopSession(new SettingsStore(folder.FullName)))
                { ShowActivated = false, ShowInTaskbar = false, IsHitTestVisible = false };
            preview.ContentRendered += (_, _) =>
            {
                var ready = preview.CurrentStatus is { IsVisible: true, Icon: Wpf.Ui.Controls.SymbolIcon { ActualWidth: > 0 } }
                    && preview.Idle.IsVisible && preview.Background != null;
                preview.Close();
                folder.Delete();
                Shutdown(ready ? 0 : 1);
            };
            preview.Show();
            return;
        }
        if (e.Args is ["--deploy", var target])
        {
            try
            {
                var location = System.IO.Path.Combine(Environment.GetFolderPath(
                    Environment.SpecialFolder.LocalApplicationData), "Programs", "Ytiv");
                if (!string.Equals(location, target, StringComparison.OrdinalIgnoreCase))
                    throw new System.IO.InvalidDataException();
                Distribution.ReleaseSwitch.Apply(AppContext.BaseDirectory, location);
                Shutdown(0);
            }
            catch (Exception) { Shutdown(1); }
            return;
        }
        instance = new SingleInstance("Ytiv.Desktop", () =>
            Dispatcher.BeginInvoke(() => tray?.Open()));
        if (!instance.IsPrimary)
        {
            Shutdown(e.Args.Contains("--cleanup") ? 1 : 0);
            return;
        }
        var store = SettingsStore.ForCurrentUser();
        var login = new LoginStartup(new CurrentUserRunEntry(), Environment.ProcessPath!);
        var integration = new Distribution.ChromeIntegration(AppContext.BaseDirectory,
            System.IO.Path.GetDirectoryName(store.FilePath)!, new Distribution.HostRegistration());
        var edge = new Distribution.ChromeIntegration(AppContext.BaseDirectory,
            System.IO.Path.GetDirectoryName(store.FilePath)!, new Distribution.HostRegistration(true), true);
        if (e.Args is ["--cleanup", "keep" or "delete"])
        {
            try
            {
                Distribution.Cleanup.Run(store, login, integration, e.Args[1] == "keep", edge);
                Shutdown(0);
            }
            catch (Exception) { Shutdown(1); }
            return;
        }
        var session = new DesktopSession(store);
        var window = new MainWindow(session, login);
        window.AttachIntegration(integration, edge);
        var accounts = new Accounts(http);
        var cloud = new CloudManager(session, new(System.IO.Path.GetDirectoryName(store.FilePath)!),
            new(http), accounts.Silent);
        window.Attach(cloud, accounts.Login, accounts.CanConnect);
        _ = cloud.Start();
        var browser = new Browser.BrowserSession(session, () => cloud.ValidUntil);
        browser.RequestAccess += window.OpenRelease;
        window.AttachBrowser(browser);
        void AttachBrowser(Distribution.ChromeIntegration files, Browser.BrowserSession.Connection link)
        {
            link.Enable(false);
            files.EnabledChanged += link.Enable;
            try
            {
                link.Enable(files.Enabled);
                files.Prepare();
            }
            catch (Exception ex) when (ex is System.IO.IOException or UnauthorizedAccessException or System.Security.SecurityException)
            {
                files.NeedsRepair = true;
            }
        }
        AttachBrowser(integration, browser.Chrome);
        AttachBrowser(edge, browser.Edge);
        var chromeProcesses = new Browser.ChromeProcesses("chrome", @"Google\Chrome");
        var edgeProcesses = new Browser.ChromeProcesses("msedge", @"Microsoft\Edge");
        session.Changed += () =>
        {
            browser.Observe(chromeProcesses.Running());
            browser.ObserveEdge(edgeProcesses.Running());
        };
        listener = new(Ytiv.NativeMessaging.LocalPipe.Name, data => Dispatcher.InvokeAsync(() => browser.Reply(data)).Task);
        MainWindow = window;
        monitor = new SystemMonitor(Dispatcher, session);
        windows = new(Dispatcher);
        tray = new Tray(window, session, Shutdown);
        guard = new(session, windows, browser);
        window.AttachGuard(guard);
        guard.Notice += () => tray.Notify(guard.Warning.Length > 0 ? guard.Warning : "应用已切离，点击查看限制或申请放行。");
        if (!e.Args.Contains("--background") || session.NeedsRecovery)
            window.OpenStatus();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        listener?.Dispose();
        guard?.Dispose();
        windows?.Dispose();
        http.Dispose();
        monitor?.Dispose();
        tray?.Dispose();
        instance?.Dispose();
        base.OnExit(e);
    }
}
