using System.Windows;
using System.Net.Http;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public partial class App : Application
{
    private readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false })
        { Timeout = TimeSpan.FromSeconds(15) };
    private SystemMonitor? monitor;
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
        MainWindow = window;
        monitor = new SystemMonitor(Dispatcher, session);
        tray = new Tray(window, session, Shutdown);
        if (!e.Args.Contains("--background") || session.NeedsRecovery)
            window.Show();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        http.Dispose();
        monitor?.Dispose();
        tray?.Dispose();
        instance?.Dispose();
        base.OnExit(e);
    }
}
