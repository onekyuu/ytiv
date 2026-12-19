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
        instance = new SingleInstance("Ytiv.Desktop", () =>
            Dispatcher.BeginInvoke(() => tray?.Open()));
        if (!instance.IsPrimary)
        {
            Shutdown();
            return;
        }
        var store = SettingsStore.ForCurrentUser();
        var session = new DesktopSession(store);
        var login = new LoginStartup(new CurrentUserRunEntry(), Environment.ProcessPath!);
        var window = new MainWindow(session, login);
        var accounts = new Accounts(http);
        var cloud = new CloudManager(session, new(System.IO.Path.GetDirectoryName(store.FilePath)!),
            new(http), accounts.Silent);
        window.Attach(cloud, accounts.Login);
        _ = cloud.Start();
        var browser = new Browser.BrowserSession(session, () => cloud.ValidUntil);
        browser.RequestAccess += window.OpenRelease;
        session.Changed += () =>
        {
            browser.Observe(Browser.ChromeProcesses.Running());
            window.BrowserStatus.Text = browser.Fallback ? "网站规则超过 10 秒未同步，暂时限制 Chrome。请检查扩展或修复集成。" :
                browser.Connected ? "最近同步的配置已连接 · 无痕" + (browser.Incognito ? "已授权" : "未授权") :
                "尚未收到近期同步。请在每个 Chrome 配置分别加载扩展。";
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
            window.Show();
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
