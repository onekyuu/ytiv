using System.Windows;

namespace Ytiv.Desktop;

public partial class App : Application
{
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
        var session = new DesktopSession(SettingsStore.ForCurrentUser());
        var login = new LoginStartup(new CurrentUserRunEntry(), Environment.ProcessPath!);
        var window = new MainWindow(session, login);
        MainWindow = window;
        monitor = new SystemMonitor(Dispatcher, session);
        tray = new Tray(window, session, Shutdown);
        if (!e.Args.Contains("--background") || session.NeedsRecovery)
            window.Show();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        monitor?.Dispose();
        tray?.Dispose();
        instance?.Dispose();
        base.OnExit(e);
    }
}
